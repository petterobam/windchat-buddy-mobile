import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..', 'builtin-generation');
const entries = [
  'lib/image-generation.js',
  'lib/image-generation-settings.js',
  'lib/video-generation.js',
  'lib/video-generation-settings.js',
];

test('built-in generation entrypoints have all local dependency chunks', () => {
  const seen = new Set();
  const pending = entries.map((entry) => resolve(root, entry));
  while (pending.length) {
    const file = pending.pop();
    if (seen.has(file)) continue;
    seen.add(file);
    assert.ok(existsSync(file), `missing local dependency ${file}`);
    const source = readFileSync(file, 'utf8');
    for (const match of source.matchAll(/(?:from|import)\s*["'](\.[^"']+)["']/g)) {
      pending.push(resolve(dirname(file), match[1]));
    }
  }
});

test('mobile generation uses the authenticated Chat model proxy', () => {
  const contract = readFileSync(resolve(root, 'lib/huace-maas-contract-CPYgaPQA.js'), 'utf8');
  const image = readFileSync(resolve(root, 'lib/image-generation.js'), 'utf8');
  const video = readFileSync(resolve(root, 'lib/video-generation.js'), 'utf8');
  assert.match(contract, /https:\/\/chat\.huacemedia\.com\/api\/mobile\/model-proxy/);
  for (const source of [image, video]) {
    assert.match(source, /source\.pathname\.startsWith\("\/queue\/"\)/);
    assert.match(source, /\/v1\$\{source\.pathname\}/);
  }
});

test('built-in image and video switches default off', () => {
  const image = readFileSync(resolve(root, 'lib/image-generation-config-BjAA3yzv.js'), 'utf8');
  const video = readFileSync(resolve(root, 'lib/video-generation-config-BUhrFCcd.js'), 'utf8');
  assert.match(image, /enabled: z\.boolean\(\)\.default\(false\)/);
  assert.match(video, /enabled: z\.boolean\(\)\.default\(false\)/);
});

test('bundled catalogs cover the account queue models', () => {
  const images = JSON.parse(readFileSync(resolve(root, 'assets/image-models.json'), 'utf8'));
  const videos = JSON.parse(readFileSync(resolve(root, 'assets/video-models.json'), 'utf8'));
  assert.ok(images.models.some((model) => model.id === 'pai-image'));
  assert.ok(images.models.some((model) => model.id === 'pai-image-pro'));
  assert.ok(videos.models.some((model) => model.id === 'pai-video-2.5'));
});

test('runtime ships one writable profile bundle instead of overlay-owned settings', () => {
  const runtime = readFileSync(resolve(root, '..', 'lib', 'rtbuild.py'), 'utf8');
  const manifest = JSON.parse(readFileSync(resolve(root, 'package.json'), 'utf8'));
  const patch = readFileSync(resolve(root, 'cordis.patch.yml'), 'utf8');
  assert.equal(manifest.dsh.bundle.patch, './cordis.patch.yml');
  assert.match(patch, /id: desktop-image-generation/);
  assert.match(patch, /id: desktop-video-generation/);
  assert.match(runtime, /BUILTIN_GENERATION_SRC/);
  assert.doesNotMatch(runtime, /desktop-image-generation-settings[\s\S]{0,200}name: %s\/lib\/image-generation-settings/);
});
