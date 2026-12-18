#!/usr/bin/env python3
"""Wait for an uploaded TestFlight build and attach it to a beta group.

Uses the App Store Connect API with the same API-key credentials as altool. The
JWT and private key are never printed. A successful run means Apple reports the
exact build as VALID and the build's betaGroups relationship contains the group.
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

API = 'https://api.appstoreconnect.apple.com'


class GroupAssignmentError(RuntimeError):
    pass


class TransientGroupAssignmentError(GroupAssignmentError):
    """A retryable transport, rate-limit or server error."""


class AppStoreConnect:
    def __init__(self, key_id: str, issuer_id: str, key_path: Path):
        self.key_id = key_id
        self.issuer_id = issuer_id
        self.key_path = key_path
        self.token = ''
        self.refresh_at = 0.0

    def _refresh(self) -> None:
        result = subprocess.run(
            [
                'xcrun', 'altool', '--generate-jwt',
                '--apiKey', self.key_id,
                '--apiIssuer', self.issuer_id,
                '--p8-file-path', str(self.key_path),
            ],
            text=True,
            capture_output=True,
            timeout=60,
        )
        if result.returncode != 0:
            raise GroupAssignmentError('altool could not generate an App Store Connect JWT')
        # New altool writes the token to stderr; older builds wrote stdout.
        lines = (result.stdout + '\n' + result.stderr).splitlines()
        token = next((line.strip() for line in reversed(lines) if line.strip().startswith('eyJ')), '')
        if not token:
            raise GroupAssignmentError('altool returned no App Store Connect JWT')
        self.token = token
        # altool issues a 20-minute token; refresh conservatively before then.
        self.refresh_at = time.monotonic() + 10 * 60

    def request(self, method: str, path: str, body: dict | None = None, retry_auth: bool = True):
        if not self.token or time.monotonic() >= self.refresh_at:
            self._refresh()
        data = None
        headers = {'Authorization': f'Bearer {self.token}', 'Accept': 'application/json'}
        if body is not None:
            data = json.dumps(body).encode()
            headers['Content-Type'] = 'application/json'
        request = urllib.request.Request(API + path, data=data, headers=headers, method=method)
        try:
            with urllib.request.urlopen(request, timeout=120) as response:
                raw = response.read()
                return json.loads(raw) if raw else None
        except urllib.error.HTTPError as error:
            detail = error.read().decode('utf-8', 'replace')[:1200]
            if error.code == 401 and retry_auth:
                self._refresh()
                return self.request(method, path, body, retry_auth=False)
            error_type = TransientGroupAssignmentError if error.code in {408, 425, 429, 500, 502, 503, 504} else GroupAssignmentError
            raise error_type(f'App Store Connect API {method} {path}: HTTP {error.code}: {detail}') from None
        except (urllib.error.URLError, TimeoutError, ConnectionError, json.JSONDecodeError) as error:
            raise TransientGroupAssignmentError(
                f'App Store Connect API {method} {path}: transient transport error: {error}'
            ) from None


def is_retryable_assignment_error(error: BaseException) -> bool:
    if isinstance(error, TransientGroupAssignmentError):
        return True
    text = str(error)
    # A build/group relationship can be briefly unavailable after VALID, and an
    # idempotent retry can receive a conflict because another poll already added
    # it. Verification on the next iteration decides whether we are done.
    return any(marker in text for marker in ('HTTP 404', 'HTTP 409', 'not attached'))


def _next_poll(deadline: float, poll_seconds: int) -> float:
    return max(0.05, min(float(poll_seconds), max(0.05, deadline - time.monotonic())))


def find_build(client: AppStoreConnect, app_id: str, build_number: str) -> dict:
    query = urllib.parse.urlencode({
        'filter[app]': app_id,
        'filter[version]': build_number,
        'limit': '200',
    })
    payload = client.request('GET', f'/v1/builds?{query}')
    matches = [
        build for build in (payload or {}).get('data', [])
        if build.get('attributes', {}).get('version') == build_number
    ]
    if len(matches) > 1:
        matches = [build for build in matches if not build.get('attributes', {}).get('expired')]
    if len(matches) != 1:
        return None
    return matches[0]


def attach_group(client: AppStoreConnect, build_id: str, group_id: str) -> None:
    # Both relationship directions are documented by App Store Connect, but
    # their projections can become readable at different times. A VALID build
    # can still return 404 on the build-side POST while the group-side POST is
    # already accepted, so try the build side first and fall back on 404.
    try:
        client.request(
            'POST',
            f'/v1/builds/{build_id}/relationships/betaGroups',
            {'data': [{'type': 'betaGroups', 'id': group_id}]},
        )
        return
    except GroupAssignmentError as error:
        if 'HTTP 404' not in str(error):
            raise
    client.request(
        'POST',
        f'/v1/betaGroups/{group_id}/relationships/builds',
        {'data': [{'type': 'builds', 'id': build_id}]},
    )


def verify_group(client: AppStoreConnect, build_id: str, group_id: str, group_name: str) -> dict:
    payload = client.request('GET', f'/v1/betaGroups/{group_id}/relationships/builds')
    build_ids = {
        item.get('id') for item in (payload or {}).get('data', [])
        if item.get('type') == 'builds'
    }
    if build_id not in build_ids:
        raise GroupAssignmentError(f'build {build_id} is not attached to beta group {group_id}')
    group = client.request('GET', f'/v1/betaGroups/{group_id}')
    data = (group or {}).get('data') or {}
    actual = data.get('attributes', {}).get('name', '')
    if group_name and actual != group_name:
        raise GroupAssignmentError(
            f'beta group {group_id} is {actual!r}, expected {group_name!r}'
        )
    return data


def ensure_group_assignment(
    client: AppStoreConnect,
    *,
    app_id: str,
    build_number: str,
    group_id: str,
    group_name: str,
    deadline: float,
    poll_seconds: int,
    sleep=time.sleep,
) -> tuple[dict, dict]:
    """Wait for VALID, attach the group, and verify it, retrying until deadline.

    A dropped HTTP connection or a temporary App Store Connect error must not
    leave a valid uploaded build stranded outside the tester group. The
    operation is idempotent: an already-attached build succeeds by verification
    alone, and an ambiguous relationship write is checked before retrying.
    """
    last_state = 'not-found'
    last_error = ''
    while time.monotonic() < deadline:
        try:
            build = find_build(client, app_id, build_number)
            if build:
                last_state = build.get('attributes', {}).get('processingState', 'UNKNOWN')
                if last_state in {'FAILED', 'INVALID'}:
                    raise GroupAssignmentError(
                        f'build {build_number} processing state is {last_state}'
                    )
                if last_state == 'VALID':
                    build_id = build['id']
                    try:
                        return build, verify_group(client, build_id, group_id, group_name)
                    except GroupAssignmentError as error:
                        if not is_retryable_assignment_error(error):
                            raise
                        # The build may already be grouped but the relationship
                        # projection is stale. Attach idempotently and verify
                        # again; a conflict is retried and resolved by readback.
                        attach_group(client, build_id, group_id)
                        return build, verify_group(client, build_id, group_id, group_name)
        except GroupAssignmentError as error:
            if not is_retryable_assignment_error(error):
                raise
            last_error = str(error)
        if last_state == 'VALID' and last_error:
            print(f'TestFlight build {build_number}: VALID; group assignment retrying: {last_error}', file=sys.stderr, flush=True)
        else:
            print(f'TestFlight build {build_number}: {last_state}', file=sys.stderr, flush=True)
        sleep(_next_poll(deadline, poll_seconds))
    detail = f' (last error: {last_error})' if last_error else ''
    raise GroupAssignmentError(
        f'build {build_number} could not be grouped within the deadline '
        f'(state: {last_state}){detail}'
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--app-id', required=True)
    parser.add_argument('--build-number', required=True)
    parser.add_argument('--group-id', required=True)
    parser.add_argument('--group-name', default='')
    parser.add_argument('--key-id', required=True)
    parser.add_argument('--issuer-id', required=True)
    parser.add_argument('--key-path', type=Path, required=True)
    parser.add_argument('--timeout-seconds', type=int, default=2700)
    parser.add_argument('--poll-seconds', type=int, default=15)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()

    if not args.key_path.is_file():
        raise SystemExit(f'API private key not found: {args.key_path}')
    if args.timeout_seconds <= 0 or args.poll_seconds <= 0:
        raise SystemExit('timeouts must be positive')

    client = AppStoreConnect(args.key_id, args.issuer_id, args.key_path)
    deadline = time.monotonic() + args.timeout_seconds
    build, group = ensure_group_assignment(
        client,
        app_id=args.app_id,
        build_number=args.build_number,
        group_id=args.group_id,
        group_name=args.group_name,
        deadline=deadline,
        poll_seconds=args.poll_seconds,
    )
    build_id = build['id']
    result = {
        'schema': 1,
        'build_id': build_id,
        'build_number': args.build_number,
        'processing_state': 'VALID',
        'group_id': args.group_id,
        'group_name': group.get('attributes', {}).get('name', ''),
        'assigned': True,
    }
    encoded = json.dumps(result, ensure_ascii=False, indent=2) + '\n'
    if args.output:
        temporary = args.output.with_name(args.output.name + '.tmp')
        temporary.write_text(encoded, encoding='utf-8')
        os.replace(temporary, args.output)
    print(encoded, end='')
    return 0


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except GroupAssignmentError as error:
        print(f'error: {error}', file=sys.stderr)
        raise SystemExit(1)
