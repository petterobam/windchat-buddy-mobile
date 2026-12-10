import assert from 'node:assert/strict'
import test from 'node:test'
import { pathToFileURL } from 'node:url'
import { join } from 'node:path'
import { readFileSync } from 'node:fs'

const root = new URL('../bridge/dsh-go-bridge/lib/', import.meta.url)
const { createProvider, apply } = await import(pathToFileURL(join(root.pathname, 'maas-web-search.js')).href)

test('provider normalizes the MaaS relay result and sends the short-lived credential', async t => {
  const calls = []
  const original = globalThis.fetch
  t.after(() => { globalThis.fetch = original })
  globalThis.fetch = async (url, init) => {
    calls.push({ url, init })
    return new Response(JSON.stringify({
      success: true,
      data: {
        results: [
          { title: '有风', url: 'https://example.com/a', content: '摘要', date: '2026-12-09T08:00:00Z' },
          { title: 'bad', url: 'javascript:alert(1)' },
        ],
      },
    }), { status: 200, headers: { 'content-type': 'application/json' } })
  }
  const provider = createProvider({
    endpoint: 'https://chat.example/api/mobile/model-proxy/v1/search/web',
    resolveCredential: async () => ({ value: 'short-lived-token' }),
  })
  assert.equal(provider.id, 'huace-maas')
  assert.equal(provider.available(), true)
  const result = await provider.search({ query: '有风 Buddy', maxResults: 12 })
  assert.deepEqual(result.sources, [{
    url: 'https://example.com/a',
    title: '有风',
    snippet: '摘要',
    publishedAt: '2026-12-09',
  }])
  assert.equal(calls.length, 1)
  assert.equal(calls[0].init.headers.authorization, 'Bearer short-lived-token')
  assert.deepEqual(JSON.parse(calls[0].init.body), {
    query: '有风 Buddy',
    max_results: 12,
    search_type: 'web',
  })
})

test('provider fails closed when the app credential is missing', async () => {
  const provider = createProvider({ resolveCredential: async () => undefined })
  await assert.rejects(
    provider.search({ query: 'x' }),
    error => error.code === 'WEB_PROVIDER_UNAVAILABLE',
  )
})

test('apply registers one provider over the supplied endpoint', () => {
  const registered = []
  const disposers = []
  const ctx = {
    credentials: { resolve: async () => ({ value: 'token' }) },
    web: { registerSearchProvider: provider => { registered.push(provider); return () => {} } },
    effect: fn => { disposers.push(fn()) },
  }
  apply(ctx, {
    endpoint: 'https://chat.example/api/mobile/model-proxy/v1/search/web',
    apiKeyEnv: 'HUACE_MAAS_API_KEY',
  })
  assert.equal(registered.length, 1)
  assert.equal(disposers.length, 1)
  assert.equal(registered[0].id, 'huace-maas')
})


test('runtime overlay installs the provider and pins the web seam to it', () => {
  const source = readFileSync(new URL('../lib/rtbuild.py', import.meta.url), 'utf8')
  assert.match(source, /id: windchat-mobile-web-search/)
  assert.match(source, /maas-web-search\.js/)
  assert.match(source, /searchProvider: huace-maas/)
  assert.match(source, /fetchProvider: http/)
  assert.match(source, /id: web-search-deepseek/)
  assert.match(source, /disabled: true/)
})
