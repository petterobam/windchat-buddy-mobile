// Mobile-owned web search provider. It calls the authenticated mobile model
// proxy, which exchanges the short-lived app credential for the user's MaaS
// key server-side. The real MaaS key never reaches the phone.

export const name = 'windchat-mobile-web-search'
export const inject = ['web', 'credentials']

const DEFAULT_ENDPOINT = 'https://chat.huacemedia.com/api/mobile/model-proxy/v1/search/web'
const DEFAULT_KEY_REF = 'HUACE_MAAS_API_KEY'
const MAX_RESULTS = 50
const DEFAULT_RESULTS = 8
const DEFAULT_TIMEOUT_MS = 30_000

class MaasWebError extends Error {
  constructor(message, code, cause) {
    super(message, cause === undefined ? undefined : { cause })
    this.name = 'WebError'
    this.code = code
  }
}

function stringValue(...values) {
  for (const value of values) {
    if (typeof value === 'string' && value.trim()) return value.trim()
  }
  return undefined
}

function httpUrl(value) {
  try {
    const url = new URL(value)
    return url.protocol === 'https:' || url.protocol === 'http:' ? url.toString() : undefined
  } catch {
    return undefined
  }
}

function sourceDate(value) {
  const text = stringValue(value)
  if (!text) return undefined
  const match = /^\d{4}-\d{2}-\d{2}/.exec(text)
  return match?.[0]
}

function normalizeSource(value) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return undefined
  const url = httpUrl(stringValue(value.url, value.link) ?? '')
  if (!url) return undefined
  const title = stringValue(value.title, value.name)
  const snippet = stringValue(value.content, value.snippet, value.summary)
  const publishedAt = sourceDate(value.date ?? value.publishedAt ?? value.publish_time)
  return {
    url,
    ...(title === undefined ? {} : { title }),
    ...(snippet === undefined ? {} : { snippet }),
    ...(publishedAt === undefined ? {} : { publishedAt }),
  }
}

function relayFailure(payload) {
  const error = payload?.error
  if (typeof error === 'string' && error.trim()) return error.trim()
  if (error && typeof error === 'object') {
    const message = stringValue(error.message)
    if (message) return message
  }
  return stringValue(payload?.message, payload?.msg)
}

function normalizePayload(payload) {
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) {
    throw new MaasWebError('The search relay returned an unreadable response body', 'WEB_PROVIDER_ERROR')
  }
  if (payload.success === false) {
    throw new MaasWebError(relayFailure(payload) ?? 'The search relay rejected this search', 'WEB_PROVIDER_ERROR')
  }
  const data = payload.data
  const results = Array.isArray(data?.results)
    ? data.results
    : Array.isArray(payload.results) ? payload.results : undefined
  if (!results) {
    throw new MaasWebError('The search relay returned no results list', 'WEB_PROVIDER_ERROR')
  }
  const sources = results.map(normalizeSource).filter(Boolean)
  return { sources, truncated: false }
}

function maxResults(value) {
  if (!Number.isInteger(value)) return DEFAULT_RESULTS
  return Math.min(Math.max(value, 1), MAX_RESULTS)
}

function abortError(signal, fallback) {
  return new MaasWebError('Web search was aborted', 'WEB_ABORTED', signal?.aborted ? signal.reason : fallback)
}

export function createProvider({ resolveCredential, endpoint = DEFAULT_ENDPOINT, timeoutMs = DEFAULT_TIMEOUT_MS } = {}) {
  return {
    id: 'huace-maas',
    available() {
      return true
    },
    async search(request, signal) {
      if (signal?.aborted) throw abortError(signal)
      const credential = await resolveCredential()
      if (!credential?.value) {
        throw new MaasWebError('Sign in to WindChat and sync models before using web search', 'WEB_PROVIDER_UNAVAILABLE')
      }
      const controller = new AbortController()
      const forward = () => controller.abort(signal?.reason)
      signal?.addEventListener('abort', forward, { once: true })
      const timer = setTimeout(() => controller.abort(new Error('search timed out')), timeoutMs)
      try {
        const response = await fetch(endpoint, {
          method: 'POST',
          headers: {
            authorization: `Bearer ${credential.value}`,
            'content-type': 'application/json',
            accept: 'application/json',
            'user-agent': 'wind-buddy-mobile',
          },
          body: JSON.stringify({
            query: request.query,
            max_results: maxResults(request.maxResults),
            search_type: 'web',
          }),
          signal: controller.signal,
        })
        let payload
        try {
          payload = await response.json()
        } catch (cause) {
          throw new MaasWebError(`The search relay returned HTTP ${response.status} without JSON`, 'WEB_PROVIDER_ERROR', cause)
        }
        if (!response.ok) {
          throw new MaasWebError(relayFailure(payload) ?? `The search relay returned HTTP ${response.status}`, 'WEB_PROVIDER_ERROR')
        }
        return normalizePayload(payload)
      } catch (error) {
        if (controller.signal.aborted) throw abortError(signal, error)
        if (error instanceof MaasWebError) throw error
        throw new MaasWebError('The web search relay is unavailable', 'WEB_PROVIDER_ERROR', error)
      } finally {
        clearTimeout(timer)
        signal?.removeEventListener('abort', forward)
      }
    },
  }
}

export function apply(ctx, config = {}) {
  const endpoint = typeof config.endpoint === 'string' && httpUrl(config.endpoint) ? config.endpoint : DEFAULT_ENDPOINT
  const apiKeyEnv = typeof config.apiKeyEnv === 'string' && config.apiKeyEnv.trim() ? config.apiKeyEnv.trim() : DEFAULT_KEY_REF
  const timeoutMs = Number.isSafeInteger(config.timeoutMs) && config.timeoutMs >= 1000 ? config.timeoutMs : DEFAULT_TIMEOUT_MS
  const provider = createProvider({
    endpoint,
    timeoutMs,
    resolveCredential: () => ctx.credentials.resolve(apiKeyEnv),
  })
  ctx.effect(() => ctx.web.registerSearchProvider(provider), 'windchat-mobile-web-search: MaaS relay provider')
}
