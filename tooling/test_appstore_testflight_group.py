#!/usr/bin/env python3
"""Unit tests for TestFlight build-to-group assignment."""
import importlib.util
from pathlib import Path
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location('tf_group', ROOT / 'tooling/appstore_testflight_group.py')
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class TestFlightGroupTests(unittest.TestCase):
    def test_find_build_matches_the_exact_build_number(self):
        client = mock.Mock()
        client.request.return_value = {'data': [
            {'id': 'old', 'attributes': {'version': '2030491000', 'processingState': 'VALID'}},
            {'id': 'wanted', 'attributes': {'version': '2030492000', 'processingState': 'PROCESSING'}},
        ]}
        build = MODULE.find_build(client, 'app-id', '2030492000')
        self.assertEqual(build['id'], 'wanted')
        self.assertIn('filter%5Bversion%5D=2030492000', client.request.call_args.args[1])

    def test_attach_group_uses_the_build_relationship_endpoint(self):
        client = mock.Mock()
        MODULE.attach_group(client, 'build-id', 'group-id')
        method, path = client.request.call_args.args[:2]
        self.assertEqual(method, 'POST')
        self.assertEqual(path, '/v1/builds/build-id/relationships/betaGroups')
        self.assertEqual(
            client.request.call_args.args[2],
            {'data': [{'type': 'betaGroups', 'id': 'group-id'}]},
        )

    def test_attach_group_falls_back_to_the_group_relationship_on_404(self):
        client = mock.Mock()
        client.request.side_effect = [
            MODULE.GroupAssignmentError('App Store Connect API POST: HTTP 404: missing build relationship'),
            None,
        ]
        MODULE.attach_group(client, 'build-id', 'group-id')
        method, path = client.request.call_args_list[1].args[:2]
        self.assertEqual(method, 'POST')
        self.assertEqual(path, '/v1/betaGroups/group-id/relationships/builds')
        self.assertEqual(
            client.request.call_args_list[1].args[2],
            {'data': [{'type': 'builds', 'id': 'build-id'}]},
        )

    def test_verify_group_requires_the_expected_name(self):
        client = mock.Mock()
        client.request.side_effect = [
            {'data': [{'type': 'builds', 'id': 'build-id'}]},
            {'data': {'type': 'betaGroups', 'id': 'group-id', 'attributes': {'name': 'Wind Buddy Internal'}}},
        ]
        group = MODULE.verify_group(client, 'build-id', 'group-id', 'Wind Buddy Internal')
        self.assertEqual(group['id'], 'group-id')
        client.request.side_effect = [
            {'data': [{'type': 'builds', 'id': 'build-id'}]},
            {'data': {'type': 'betaGroups', 'id': 'group-id', 'attributes': {'name': 'Other Group'}}},
        ]
        with self.assertRaisesRegex(MODULE.GroupAssignmentError, 'expected'):
            MODULE.verify_group(client, 'build-id', 'group-id', 'Wind Buddy Internal')

    def test_verify_group_rejects_a_missing_association(self):
        client = mock.Mock()
        client.request.return_value = {'data': []}
        with self.assertRaisesRegex(MODULE.GroupAssignmentError, 'not attached'):
            MODULE.verify_group(client, 'build-id', 'group-id', 'Wind Buddy Internal')


if __name__ == '__main__':
    unittest.main()
