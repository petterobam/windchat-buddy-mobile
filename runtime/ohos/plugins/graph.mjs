import { createRequire } from 'node:module';
import { parseRegistrySpec, registryError, secureUrl } from './registry.mjs';

const semver = createRequire(new URL('../../../package.json', import.meta.url))('semver');
const maxNodes = 512;
const object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
function fields(manifest, name) {
  const value = manifest[name] ?? {};
  if (!object(value)) throw registryError(`${manifest.name}: invalid ${name}`);
  return value;
}
function compatiblePlatform(manifest) {
  for (const [field, current] of [['os', 'openharmony'], ['cpu', 'arm64']]) {
    if (manifest[field] === undefined) continue;
    const values = manifest[field];
    if (!Array.isArray(values) || values.some(v => typeof v !== 'string'))
      throw registryError(`${manifest.name}: invalid ${field}`);
    if (values.includes('!' + current)) return false;
    const positive = values.filter(v => !v.startsWith('!'));
    if (positive.length && !positive.includes(current) && !positive.includes('any')) return false;
  }
  return true;
}
function integrityOf(manifest) {
  const value = manifest.dist?.integrity;
  if (typeof value !== 'string' || !value.trim()) throw registryError(`${manifest.name}: missing integrity`);
  let supported = false;
  for (const token of value.trim().split(/\s+/)) {
    const match = /^(sha256|sha384|sha512)-([A-Za-z0-9+/]+={0,2})$/.exec(token);
    if (!match) throw registryError(`${manifest.name}: unsupported integrity`);
    const bytes = Buffer.from(match[2], 'base64');
    if (bytes.length !== Number(match[1].slice(3)) / 8 || bytes.toString('base64') !== match[2])
      throw registryError(`${manifest.name}: invalid integrity`);
    supported = true;
  }
  if (!supported) throw registryError(`${manifest.name}: unsupported integrity`);
  return value;
}
function compatibleHostVersion(host, range) {
  if (semver.satisfies(host.version, range, { includePrerelease: true })) return true;
  // Chat releases can pin peers to the exact DSH/Cordis patch they were
  // built against. The mobile Host is newer within the same compatibility
  // lane, so accept a higher patch while retaining the major/minor guard.
  if (!/^(?:\^|~)?\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$/.test(range))
    return false;
  const minimum = semver.minVersion(range);
  if (!minimum || semver.lt(host.version, minimum)) return false;
  if (minimum.major !== 0) return host.version.startsWith(`${minimum.major}.`);
  if (minimum.minor !== 0) return host.version.startsWith(`0.${minimum.minor}.`);
  return host.version.startsWith(`0.0.${minimum.patch}`);
}
function hostEdge(manifest, name, range, hostPackages) {
  if (typeof range !== 'string' || !semver.validRange(range))
    throw registryError(`${manifest.name}: unsupported host dependency range ${name}`);
  const host = hostPackages.get(name);
  if (!host) return;
  if (!compatibleHostVersion(host, range))
    throw registryError(`${manifest.name}: host peer ${name}@${range} is incompatible with ${host.version}`);
  return { type: 'host', name, version: host.version, packageDir: host.packageDir,
    ...(host.declarer === undefined ? {} : { declarer: host.declarer }) };
}

/** Resolve a complete fixed graph without writing profile files or importing package code. */
export async function resolveGraph({ spec, rootManifest, registryClient, hostPackages = new Map(), signal }) {
  const nodes = new Map();
  async function visitManifest(manifest, optional = false, local = false) {
    signal?.throwIfAborted();
    if (!object(manifest) || typeof manifest.name !== 'string' || typeof manifest.version !== 'string' ||
        !semver.valid(manifest.version)) {
      throw registryError('Invalid package manifest');
    }
    parseRegistrySpec(`${manifest.name}@${manifest.version}`);
    if (!compatiblePlatform(manifest)) {
      if (optional) return;
      throw registryError(`${manifest.name}: incompatible OHOS arm64 platform`);
    }
    const id = `${manifest.name}@${manifest.version}`;
    if (nodes.has(id)) return id;
    if (nodes.size >= maxNodes) throw registryError('Plugin graph exceeds 512 packages');
    const scripts = fields(manifest, 'scripts');
    if (['preinstall', 'install', 'postinstall'].some(name => Object.hasOwn(scripts, name)))
      throw registryError(`${manifest.name}: installation script is unsupported`);
    if (manifest.gypfile === true) throw registryError(`${manifest.name}: native build is unsupported`);
    const node = { id, name: manifest.name, version: manifest.version,
      resolved: local ? null : secureUrl(manifest.dist?.tarball).href,
      integrity: local ? null : integrityOf(manifest), manifest,
      source: local ? 'local' : 'registry',
      dependencies: {}, peers: {}, omitted: {} };
    nodes.set(id, node);
    const peerMeta = fields(manifest, 'peerDependenciesMeta');
    for (const [name, range] of Object.entries(fields(manifest, 'peerDependencies'))) {
      parseRegistrySpec(`${name}@${range}`);
      const edge = hostEdge(manifest, name, range, hostPackages);
      if (edge) Object.defineProperty(node.peers, name, { value: edge, enumerable: true });
      else if (peerMeta[name]?.optional === true) Object.defineProperty(node.omitted, name, {
        value: 'missing optional peer', enumerable: true });
      else {
        if (!semver.validRange(range))
          throw registryError(`${manifest.name}: unsupported peer dependency range ${name}`);
        const target = await visit(`${name}@${range}`);
        Object.defineProperty(node.peers, name, {
          value: { type: 'package', id: target }, enumerable: true,
        });
      }
    }
    const optionalDeps = fields(manifest, 'optionalDependencies');
    const dependencies = { ...fields(manifest, 'dependencies'), ...optionalDeps };
    for (const [name, range] of Object.entries(dependencies)) {
      if (typeof range !== 'string') throw registryError(`${manifest.name}: invalid dependency ${name}`);
      parseRegistrySpec(`${name}@${range}`);
      const peer = Object.hasOwn(node.peers, name) ? node.peers[name] : undefined;
      const host = peer?.type === 'host' ? hostEdge(manifest, name, range, hostPackages) : undefined;
      const target = host || peer ? undefined : await visit(`${name}@${range}`, Object.hasOwn(optionalDeps, name));
      if (!host && !peer && target === undefined) Object.defineProperty(node.omitted, name, {
        value: 'optional dependency excluded by platform', enumerable: true });
      else Object.defineProperty(node.dependencies, name, {
        value: host ?? peer ?? { type: 'package', id: target }, enumerable: true,
      });
    }
    return id;
  }
  async function visit(request, optional = false) {
    signal?.throwIfAborted();
    return visitManifest(await registryClient.readManifest(request), optional, false);
  }
  const root = rootManifest === undefined
    ? await visit(spec)
    : await visitManifest(structuredClone(rootManifest), false, true);
  return { schema: 1, root, nodes: [...nodes.values()] };
}
