import { lstat, realpath } from 'node:fs/promises';
import { isAbsolute, join, relative, resolve } from 'node:path';
import { registryError } from './registry.mjs';

const importRoot = '.dsh-go-imports';

/** A lexical check safe for the synchronous manager gate; disk identity is checked by resolveLocalArchive. */
export function isLocalArchiveSpec(raw) {
  if (typeof raw !== 'string' || raw.includes('\0')) return false;
  const spec = raw.trim();
  const path = spec.startsWith('file:') ? spec.slice(5) : spec;
  return isAbsolute(path) && /\.tgz$/i.test(path) && !path.includes('\\');
}

/**
 * Resolve the staged npm tarball a mobile catalogue install names. Only the
 * app-owned import directory is accepted, without symlinks or path escapes.
 */
export async function resolveLocalArchive(context, raw) {
  if (!isLocalArchiveSpec(raw)) throw registryError('Unsupported local plugin archive');
  const requested = resolve((raw.trim().startsWith('file:') ? raw.trim().slice(5) : raw.trim()));
  const root = resolve(join(context.dir, importRoot));
  let rootInfo, canonicalRoot;
  try {
    rootInfo = await lstat(root);
    canonicalRoot = await realpath(root);
  } catch { throw registryError('Plugin import directory is unavailable', 'ERR_OHOS_PLUGIN_ARCHIVE_INVALID'); }
  if (!rootInfo.isDirectory() || rootInfo.isSymbolicLink()) {
    throw registryError('Plugin import directory is not a real directory', 'ERR_OHOS_PLUGIN_ARCHIVE_INVALID');
  }
  const relativePath = relative(root, requested);
  if (relativePath === '' || relativePath.startsWith('..') || isAbsolute(relativePath)) {
    throw registryError('Plugin archive is outside the app import directory', 'ERR_OHOS_PLUGIN_ARCHIVE_INVALID');
  }
  let info, canonicalRequested;
  try {
    info = await lstat(requested);
    canonicalRequested = await realpath(requested);
  } catch { throw registryError('Plugin archive is unavailable', 'ERR_OHOS_PLUGIN_ARCHIVE_INVALID'); }
  if (!info.isFile() || info.isSymbolicLink() || info.nlink !== 1) {
    throw registryError('Plugin archive is not a regular file', 'ERR_OHOS_PLUGIN_ARCHIVE_INVALID');
  }
  // The profile root itself may be reached through an OS-owned canonical alias
  // (/var vs /private/var on Apple platforms). Nothing below the import root may
  // be a link: the canonical candidate must be exactly root-relative.
  if (canonicalRequested !== resolve(join(canonicalRoot, relativePath))) {
    throw registryError('Plugin archive path contains a link', 'ERR_OHOS_PLUGIN_ARCHIVE_INVALID');
  }
  return requested;
}
