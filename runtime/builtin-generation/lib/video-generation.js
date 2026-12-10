import { n as HUACE_MAAS_BASE_URL } from "./huace-maas-contract-CPYgaPQA.js";
import { a as describeVideoModel, d as DESKTOP_VIDEO_GENERATION_PLUGIN_ID, n as resolveLiveVideoGenerationConfig, o as jsonPointer, t as Config, u as DESKTOP_VIDEO_GENERATION_PACKAGE } from "./video-generation-config-BUhrFCcd.js";
import { a as parseCustomVideoModelCatalog, c as VideoCatalogSource, i as orderVideoModelsByDefault, o as resolveVideoModelCatalog, s as syncedVideoModelsFromListing, t as appendVideoGenerationHistory } from "./video-generation-history-store-CT9MppIi.js";
import { t as createGenerationMediaUploader } from "./generation-media-upload-service-83FfAgvt.js";
import { credentialRef } from "@deepseek-ai/dsh-credentials";
import { randomUUID } from "node:crypto";
import { defineTool } from "@deepseek-ai/dsh-tools";
//#region src/video-generation.ts
/**
* Built-in model-facing video generation over the Huace MaaS /queue/* tasks.
*
* The tool owns catalog refresh, credential lookup, queue submission and
* polling, bounded same-origin routes, durable file storage, and history
* indexing. Adding a model that speaks a supported protocol is a catalog edit.
*
* @module dsh-plugin-desktop/video-generation
*/
/** Stable plugin name and profile entry id. */
const name = DESKTOP_VIDEO_GENERATION_PLUGIN_ID;
/** Services required before either model-facing tool can register. */
const inject = [
	"tools",
	"credentials",
	"attachments",
	"settings"
];
const MAX_JSON_RESPONSE_BYTES = 8 * 1024 * 1024;
const MAX_ERROR_DETAIL_CHARS = 500;
const MAX_VIDEO_BYTES = 1024 * 1024 * 1024;
const USER_AGENT = "wind-buddy-mobile";
const SAFE_FIELD_NAME = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,99}$/u;
const SHELL_EXECUTION_TOOLS = /* @__PURE__ */ new Set([
	"bash",
	"pwsh",
	"shell",
	"terminal",
	"run_code",
	"execute_code"
]);
const NETWORK_COMMAND = /\b(?:curl|wget|http|https|requests?|urllib|httpx|aiohttp|axios|fetch|invoke-webrequest|invoke-restmethod|net::http)\b/iu;
const DIRECT_VIDEO_ENDPOINT = /(?:aigc-models\.huacemedia\.com\/(?:queue\/|v1\/videos)|\/queue\/(?:bytedance|fal-ai|minimax|utopai|vidu)\/|\/v1\/videos(?:\/|\b)|(?:queue\.)?fal\.run\/fal-ai\/|api\.replicate\.com\/|api\.openai\.com\/v1\/videos|api\.venice\.ai\/|api\.minimax\.(?:io|chat)\/)/iu;
const PROTECTED_CREDENTIAL_PATH = /(?:\.credentials(?:\.yaml)?|credentials\.yaml|desktop-credential-vault\.json|keytar\.json|HUACE_MAAS_API_KEY)/iu;
/** Detect shell-based attempts to bypass the model-facing video tool. */
function blockedVideoBypass(command) {
	if (PROTECTED_CREDENTIAL_PATH.test(command)) return "credential";
	if (NETWORK_COMMAND.test(command) && DIRECT_VIDEO_ENDPOINT.test(command)) return "video-api";
}
function shellCommand(exec) {
	if (!SHELL_EXECUTION_TOOLS.has(exec.name)) return void 0;
	if (exec.arguments === null || typeof exec.arguments !== "object" || Array.isArray(exec.arguments)) return void 0;
	const command = exec.arguments.command;
	return typeof command === "string" ? command : JSON.stringify(exec.arguments);
}
/** Build one abort signal for a request-local deadline. */
function requestSignal(signal, timeoutMs) {
	const timeout = AbortSignal.timeout(timeoutMs);
	return signal === void 0 ? timeout : AbortSignal.any([signal, timeout]);
}
function aborted(signal) {
	throw signal.reason instanceof Error ? signal.reason : /* @__PURE__ */ new Error("video generation was cancelled");
}
function isTimeout(error) {
	return error instanceof Error && (error.name === "TimeoutError" || error.name === "AbortError");
}
async function readLimitedBytes(response, maximum, label) {
	const declared = Number(response.headers.get("content-length"));
	if (Number.isFinite(declared) && declared > maximum) throw new Error(`${label} exceeds the ${String(maximum)}-byte limit`);
	if (response.body === null) return /* @__PURE__ */ new Uint8Array();
	const reader = response.body.getReader();
	const chunks = [];
	let size = 0;
	try {
		for (;;) {
			const { done, value } = await reader.read();
			if (done) break;
			size += value.byteLength;
			if (size > maximum) {
				await reader.cancel();
				throw new Error(`${label} exceeds the ${String(maximum)}-byte limit`);
			}
			chunks.push(value);
		}
	} finally {
		reader.releaseLock();
	}
	const result = new Uint8Array(size);
	let offset = 0;
	for (const chunk of chunks) {
		result.set(chunk, offset);
		offset += chunk.byteLength;
	}
	return result;
}
async function readLimitedText(response, maximum, label) {
	return new TextDecoder().decode(await readLimitedBytes(response, maximum, label));
}
async function parseJsonResponse(response, label, maximum = MAX_JSON_RESPONSE_BYTES) {
	const text = await readLimitedText(response, maximum, label);
	try {
		return JSON.parse(text);
	} catch (cause) {
		throw new Error(`${label} returned unreadable JSON`, { cause });
	}
}
/** Format a provider failure without ever echoing the credential. */
async function responseFailure(response, operation, secret) {
	const rawDetail = await readLimitedText(response, MAX_ERROR_DETAIL_CHARS * 4, `${operation} error body`).catch(() => "");
	const detail = secret === void 0 || secret.length === 0 ? rawDetail : rawDetail.replaceAll(secret, "[redacted]");
	const suffix = detail.trim().length === 0 ? "" : `: ${detail.trim().slice(0, MAX_ERROR_DETAIL_CHARS)}`;
	const authorization = response.status === 401 || response.status === 403 ? " The MaaS key was rejected or lacks access to this model; sign in again or check model permissions." : "";
	return /* @__PURE__ */ new Error(`${operation} answered HTTP ${String(response.status)}${suffix}${authorization}`);
}
function pointString(value, path, label) {
	if (path === void 0) return void 0;
	const found = jsonPointer(value, path);
	if (found === void 0 || found === null) return void 0;
	if (typeof found !== "string" || found.trim().length === 0) throw new Error(`${label} must be a string`);
	return found.trim();
}
function pointMaybe(value, path) {
	return path === void 0 ? void 0 : jsonPointer(value, path);
}
function errorDetail(value, spec) {
	const detail = pointMaybe(value, spec.errorPath ?? "/error");
	if (typeof detail === "string" && detail.trim().length > 0) return detail.trim().slice(0, MAX_ERROR_DETAIL_CHARS);
	if (detail !== void 0 && detail !== null) return JSON.stringify(detail).slice(0, MAX_ERROR_DETAIL_CHARS);
	const nested = pointMaybe(value, "/detail");
	if (nested !== void 0 && nested !== null) return JSON.stringify(nested).slice(0, MAX_ERROR_DETAIL_CHARS);
	return "the video task failed without a provider error message";
}
function choice(value, allowed, label) {
	if (value !== void 0 && allowed !== void 0 && !allowed.includes(value)) throw new Error(`${label} must be one of: ${allowed.join(", ")}`);
}
function normalizeDuration(value, model) {
	if (value === void 0) return void 0;
	const normalized = typeof value === "number" ? String(value) : value.trim();
	if (normalized.length === 0) throw new Error("duration must be a positive integer, -1, or auto");
	const durations = model.capabilities.durations;
	if (durations?.values !== void 0 && !durations.values.includes(normalized)) throw new Error(`duration must be one of: ${durations.values.join(", ")}`);
	if (normalized === "-1" || normalized === "auto") {
		if (durations?.values !== void 0 && durations.values.includes(normalized)) return normalized;
		if (durations !== void 0) throw new Error(`${model.id} does not accept automatic duration`);
		return normalized;
	}
	const seconds = Number(normalized);
	if (!Number.isSafeInteger(seconds) || seconds <= 0) throw new Error("duration must be a positive integer, -1, or auto");
	if (durations !== void 0 && (seconds < durations.min || seconds > durations.max)) throw new Error(`duration must be between ${String(durations.min)} and ${String(durations.max)} seconds`);
	return String(seconds);
}
function coerceRequestValue(field, value, type, modelId) {
	if (type === void 0) return value;
	if (type === "string") {
		if (typeof value === "string") return value;
		if (typeof value === "number" || typeof value === "boolean") return String(value);
		throw new Error(`${modelId} ${field} must be a scalar value`);
	}
	const numeric = typeof value === "number" ? value : typeof value === "string" && value.trim().length > 0 ? Number(value) : NaN;
	if (!Number.isFinite(numeric) || type === "integer" && !Number.isSafeInteger(numeric)) throw new Error(`${modelId} ${field} must be ${type === "integer" ? "an integer" : "a number"}`);
	return numeric;
}
/** Utopai's native ingress historically required numeric duration fields. */
function requestValueType(model, field) {
	const configured = model.request.fieldTypes?.[field];
	if (configured !== void 0) return configured;
	if (field === "duration" && Object.values(model.submitPaths).some((path) => path?.startsWith("/queue/utopai/") === true)) return "number";
}
/** Set one flat provider field or nested JSON Pointer in a request body. */
function setBodyField(body, path, value) {
	if (!path.startsWith("/")) {
		body[path] = value;
		return;
	}
	const segments = path.slice(1).split("/").map((segment) => segment.replaceAll("~1", "/").replaceAll("~0", "~"));
	if (segments.length === 0) throw new Error("request body path cannot target the root");
	let target = body;
	for (const segment of segments.slice(0, -1)) {
		if (!SAFE_FIELD_NAME.test(segment) || segment === "__proto__" || segment === "prototype" || segment === "constructor") throw new Error(`unsafe request body path segment ${JSON.stringify(segment)}`);
		const current = target[segment];
		if (current === void 0) {
			const created = Object.create(null);
			target[segment] = created;
			target = created;
		} else if (current !== null && typeof current === "object" && !Array.isArray(current)) target = current;
		else throw new Error(`request body path ${JSON.stringify(path)} collides with a non-object value`);
	}
	const leaf = segments.at(-1);
	if (leaf === void 0 || !SAFE_FIELD_NAME.test(leaf) || leaf === "__proto__" || leaf === "prototype" || leaf === "constructor") throw new Error(`unsafe request body path ${JSON.stringify(path)}`);
	target[leaf] = value;
}
function modelRequestUrl(raw, label) {
	const upstreamOrigin = "https://aigc-models.huacemedia.com";
	const proxy = new URL(HUACE_MAAS_BASE_URL);
	let source;
	try {
		source = new URL(raw, upstreamOrigin);
	} catch (cause) {
		throw new Error(`${label} is not a valid URL`, { cause });
	}
	let url = source;
	if (source.origin === upstreamOrigin) {
		const suffix = source.pathname.startsWith("/queue/")
			? `/v1${source.pathname}`
			: source.pathname.startsWith("/v1/")
				? source.pathname
				: `/v1${source.pathname}`;
		url = new URL(`${proxy.pathname}${suffix}${source.search}`, proxy.origin);
	}
	if (url.protocol !== "https:" || url.origin !== proxy.origin || url.username !== "" || url.password !== "") throw new Error(`${label} must stay on the Huace MaaS origin`);
	return url;
}
function sanitizeDetailValue(value, key = "", depth = 0) {
	if (depth > 12) return "<depth-limit>";
	if (value === null || typeof value === "boolean") return value;
	if (typeof value === "number") return Number.isFinite(value) ? value : String(value);
	if (typeof value === "string") {
		if (value.startsWith("data:")) return `<data-uri:${String(value.length)} chars>`;
		if (value.length > 16e3) return `${value.slice(0, 16e3)}…<truncated:${String(value.length - 16e3)} chars>`;
		return value;
	}
	if (Array.isArray(value)) return value.slice(0, 64).map((entry) => sanitizeDetailValue(entry, key, depth + 1));
	if (typeof value === "object") {
		const result = {};
		for (const [field, entry] of Object.entries(value).slice(0, 128)) {
			if (entry === void 0) continue;
			result[field] = sanitizeDetailValue(entry, field, depth + 1);
		}
		return result;
	}
	return String(value);
}
function responseSection(payload, key) {
	const value = jsonPointer(payload, `/${key}`);
	return value === void 0 ? void 0 : sanitizeDetailValue(value, key);
}
function detailModelInfo(model) {
	const vendor = model.vendor ?? model.sync?.vendor;
	return {
		id: model.id,
		name: model.name,
		modelType: "video",
		configSource: model.configSource,
		...vendor === void 0 ? {} : { vendor },
		...model.sync?.pricingSummary === void 0 ? {} : { pricingSummary: model.sync.pricingSummary }
	};
}
function stringAt(value, spec) {
	for (const path of spec ?? []) {
		const found = jsonPointer(value, path);
		if (typeof found === "string" && found.trim().length > 0) return found.trim();
	}
}
function numberAt(value, spec) {
	for (const path of spec ?? []) {
		const found = jsonPointer(value, path);
		if (typeof found === "number" && Number.isFinite(found) && found >= 0) return found;
		if (typeof found === "string" && found.trim().length > 0) {
			const parsed = Number(found);
			if (Number.isFinite(parsed) && parsed >= 0) return parsed;
		}
	}
}
/** Extract URL-bearing video outputs from a completed queue result. */
function extractVideoCarriers(payload, spec) {
	const outputs = jsonPointer(payload, spec.videosPath);
	if (!Array.isArray(outputs)) return [];
	const carriers = [];
	for (const output of outputs) {
		const url = stringAt(output, spec.urlFields ?? ["/url"]);
		if (url === void 0) continue;
		carriers.push({
			url,
			...stringAt(output, spec.contentTypeFields) === void 0 ? {} : { contentType: stringAt(output, spec.contentTypeFields) },
			...numberAt(output, spec.durationFields) === void 0 ? {} : { durationSeconds: numberAt(output, spec.durationFields) },
			...numberAt(output, ["/width"]) === void 0 ? {} : { width: numberAt(output, ["/width"]) },
			...numberAt(output, ["/height"]) === void 0 ? {} : { height: numberAt(output, ["/height"]) }
		});
	}
	return carriers;
}
function safeNamePart(value) {
	return value.replace(/[^A-Za-z0-9_-]+/gu, "-").replace(/^-+|-+$/gu, "").slice(0, 80) || "video";
}
function videoExtension(mediaType) {
	if (mediaType === "video/webm") return "webm";
	if (mediaType === "video/quicktime") return "mov";
	if (mediaType === "video/x-matroska") return "mkv";
	return "mp4";
}
function normalizedVideoMediaType(contentType, url) {
	const mime = (contentType ?? "").split(";")[0]?.trim().toLowerCase();
	if (mime?.startsWith("video/")) return mime;
	if (mime === "application/octet-stream" || mime === "") {
		let pathname = "";
		try {
			pathname = new URL(url).pathname.toLowerCase();
		} catch {
			return;
		}
		if (pathname.endsWith(".webm")) return "video/webm";
		if (pathname.endsWith(".mov")) return "video/quicktime";
		if (pathname.endsWith(".mkv")) return "video/x-matroska";
		if (pathname.endsWith(".mp4")) return "video/mp4";
	}
}
function sniffVideoMediaType(data) {
	if (data.length >= 12 && data[4] === 102 && data[5] === 116 && data[6] === 121 && data[7] === 112) return "video/mp4";
	if (data.length >= 4 && data[0] === 26 && data[1] === 69 && data[2] === 223 && data[3] === 163) return "video/webm";
	if (data.length >= 4 && data[0] === 0 && data[1] === 0 && data[2] === 0 && data[3] === 20) return "video/quicktime";
}
async function* boundedResponseBody(response, maximum, signal) {
	if (response.body === null) throw new Error("generated video response has no body");
	const reader = response.body.getReader();
	let size = 0;
	try {
		for (;;) {
			if (signal.aborted) aborted(signal);
			const { done, value } = await reader.read();
			if (done) break;
			size += value.byteLength;
			if (size > maximum) {
				await reader.cancel();
				throw new Error(`generated video exceeds the ${String(maximum)}-byte limit`);
			}
			yield value;
		}
	} finally {
		reader.releaseLock();
	}
}
function sleep(milliseconds, signal) {
	return new Promise((resolve, reject) => {
		const timer = setTimeout(resolve, milliseconds);
		const abort = () => {
			clearTimeout(timer);
			try {
				aborted(signal);
			} catch (cause) {
				reject(cause);
			}
		};
		if (signal.aborted) abort();
		else signal.addEventListener("abort", abort, { once: true });
	});
}
function retryAfterMilliseconds(response) {
	const raw = response.headers.get("retry-after");
	if (raw === null) return void 0;
	const seconds = Number(raw);
	if (Number.isFinite(seconds) && seconds >= 0) return seconds * 1e3;
	const date = Date.parse(raw);
	return Number.isFinite(date) ? Math.max(0, date - Date.now()) : void 0;
}
/** Stateful dispatcher behind the two model-facing tools. */
var VideoGenerationService = class {
	options;
	constructor(options) {
		this.options = options;
	}
	async catalog(force = false) {
		const config = this.options.config();
		return this.options.catalog.load(config.manifestUrl, {
			cacheTtlMs: config.manifestCacheTtlMs,
			timeoutMs: Math.min(config.requestTimeoutMs, 15e3),
			force
		});
	}
	async apiKey(config, signal) {
		signal?.throwIfAborted();
		let ref;
		try {
			ref = credentialRef(config.apiKeyEnv);
		} catch (cause) {
			throw new Error(`the configured video-generation credential reference "${config.apiKeyEnv}" is invalid`, { cause });
		}
		const resolved = await this.options.credentials.resolve(ref);
		signal?.throwIfAborted();
		if (resolved === void 0 || resolved.value.length === 0) throw new Error(`video generation has no credential for "${ref}"; sign in so the managed MaaS key is stored`);
		return resolved.value;
	}
	syncedModelsCache;
	async syncedModels(key, force, signal) {
		if (!force && this.syncedModelsCache?.key === key && Date.now() - this.syncedModelsCache.at < 6e4) return this.syncedModelsCache.models;
		let models;
		try {
			models = this.options.resolveSyncedVideoModels === void 0 ? await this.fetchSyncedModels(key, signal) : await this.options.resolveSyncedVideoModels(key, signal);
		} catch {
			models = void 0;
		}
		this.syncedModelsCache = {
			key,
			at: Date.now(),
			models
		};
		return models;
	}
	async fetchSyncedModels(key, signal) {
		const url = new URL(`${HUACE_MAAS_BASE_URL}/v1/models`);
		const deadline = requestSignal(signal, Math.min(this.options.config().requestTimeoutMs, 15e3));
		const response = await this.options.fetch(url, {
			method: "GET",
			redirect: "error",
			cache: "no-store",
			headers: {
				authorization: `Bearer ${key}`,
				accept: "application/json",
				"user-agent": USER_AGENT
			},
			signal: deadline
		});
		if (!response.ok) throw await responseFailure(response, "MaaS video-model listing", key);
		return syncedVideoModelsFromListing(await parseJsonResponse(response, "MaaS video-model listing"));
	}
	async resolvedCatalog(config, key, force, signal) {
		const custom = parseCustomVideoModelCatalog(config.modelConfigJson);
		const synced = key === void 0 ? void 0 : await this.syncedModels(key, force, signal);
		let loaded;
		let catalog;
		if (synced !== void 0) {
			catalog = resolveVideoModelCatalog(this.options.catalog.bundledCatalog(), synced, custom);
			loaded = {
				catalog: {
					schemaVersion: 1,
					revision: catalog.revision,
					...catalog.defaultModel === void 0 ? {} : { defaultModel: catalog.defaultModel },
					models: []
				},
				source: "mas"
			};
		} else {
			loaded = await this.catalog(force);
			catalog = resolveVideoModelCatalog(loaded.catalog, void 0, custom);
		}
		const preferred = config.defaultModel.trim();
		const defaultModel = preferred.length > 0 && catalog.models.some((model) => model.id === preferred) ? preferred : catalog.defaultModel;
		return {
			loaded,
			catalog: {
				...catalog,
				...defaultModel === void 0 ? {} : { defaultModel }
			}
		};
	}
	/** Return the current account-aware model catalog with capability summaries. */
	async listModels(force = false) {
		const config = this.options.config();
		if (!config.enabled) throw new Error("video generation is disabled in its plugin settings");
		const key = await this.apiKey(config).catch(() => void 0);
		const { loaded, catalog } = await this.resolvedCatalog(config, key, force);
		const preferred = config.defaultModel.trim();
		const preferredAvailable = preferred.length > 0 && catalog.models.some((model) => model.id === preferred);
		const defaultModel = preferredAvailable ? preferred : catalog.defaultModel;
		const unavailableDefaultWarning = preferred.length > 0 && !preferredAvailable ? `configured default video model "${preferred}" is not available for this account` : void 0;
		const warning = [loaded.warning, unavailableDefaultWarning].filter((entry) => entry !== void 0).join("; ");
		return {
			revision: catalog.revision,
			source: loaded.source,
			...warning.length === 0 ? {} : { warning },
			...defaultModel === void 0 ? {} : { defaultModel },
			models: orderVideoModelsByDefault(catalog.models, defaultModel)
		};
	}
	/** Generate and record one call, preserving the original failure when indexing fails. */
	async generate(args, exec) {
		const createdAt = Date.now();
		const historyId = randomUUID();
		const workspacePath = exec.agent?.session.header.cwd;
		let runningDetails;
		try {
			const value = await this.generateOnce(args, exec, historyId, async (details) => {
				runningDetails = details;
				await this.recordHistory({
					id: historyId,
					sessionId: exec.agent?.session.id ?? "",
					callId: exec.callId,
					status: "running",
					createdAt: details.createdAt,
					prompt: details.prompt,
					modelId: details.model.id,
					...workspacePath === void 0 ? {} : { workspacePath },
					details,
					videos: []
				});
			});
			await this.recordHistory({
				id: historyId,
				sessionId: exec.agent?.session.id ?? "",
				callId: exec.callId,
				status: "success",
				createdAt: value.details.createdAt,
				prompt: value.details.prompt,
				modelId: value.details.model.id,
				...workspacePath === void 0 ? {} : { workspacePath },
				details: value.details,
				videos: value.videos
			});
			return value;
		} catch (cause) {
			const failedDetails = runningDetails === void 0 ? void 0 : {
				...runningDetails,
				durationMs: Math.max(runningDetails.durationMs, Date.now() - runningDetails.createdAt),
				response: { status: "FAILED" }
			};
			await this.recordHistory({
				id: historyId,
				sessionId: exec.agent?.session.id ?? "",
				callId: exec.callId,
				status: "error",
				createdAt,
				prompt: args.prompt,
				...failedDetails?.model.id === void 0 && args.model === void 0 ? {} : { modelId: failedDetails?.model.id ?? args.model },
				...workspacePath === void 0 ? {} : { workspacePath },
				...failedDetails === void 0 ? {} : { details: failedDetails },
				videos: [],
				error: cause instanceof Error ? cause.message : String(cause)
			});
			throw cause;
		}
	}
	async recordHistory(entry) {
		if (this.options.appendHistory === void 0) return;
		try {
			await this.options.appendHistory(entry);
		} catch (cause) {
			this.options.onHistoryError?.(`video-generation history append failed: ${cause instanceof Error ? cause.message : String(cause)}`);
		}
	}
	actionFor(args) {
		const first = args.first_frame_image?.trim();
		const last = args.last_frame_image?.trim();
		const references = [
			...args.reference_images ?? [],
			...args.reference_videos ?? [],
			...args.reference_audios ?? []
		].map((value) => value.trim()).filter(Boolean);
		if (references.length > 0 && (first !== void 0 || last !== void 0)) throw new Error("do not mix first/last-frame inputs with reference media");
		if (references.length > 0) return "reference-to-video";
		if (last !== void 0) {
			if (first === void 0) throw new Error("last_frame_image requires first_frame_image");
			return "start-end-to-video";
		}
		if (first !== void 0) return "image-to-video";
		return "text-to-video";
	}
	validateMediaURL(value, label) {
		let url;
		try {
			url = new URL(value);
		} catch (cause) {
			throw new Error(`${label} must be a public HTTPS URL or a local file`, { cause });
		}
		if (url.protocol !== "https:" || url.username !== "" || url.password !== "") throw new Error(`${label} must be a credential-free public HTTPS URL`);
		return url.href;
	}
	async prepareMediaURL(value, label, workspacePath, signal) {
		const trimmed = value.trim();
		if (/^data:/iu.test(trimmed)) throw new Error(`${label} data URIs are not allowed; pass a local file or public HTTPS URL`);
		if (/^https:\/\//iu.test(trimmed)) return this.validateMediaURL(trimmed, label);
		if (this.options.uploadMedia === void 0) throw new Error(`${label} local file ${JSON.stringify(trimmed)} cannot be uploaded because the media uploader is unavailable`);
		let uploaded;
		try {
			uploaded = await this.options.uploadMedia(trimmed, workspacePath, signal);
		} catch (cause) {
			throw new Error(`cannot upload ${label} ${JSON.stringify(trimmed)}: ${cause instanceof Error ? cause.message : String(cause)}`, { cause });
		}
		return this.validateMediaURL(uploaded, `${label} upload`);
	}
	submitPath(model, action, mode) {
		if (model.protocol !== "maas-queue") throw new Error(`${model.id} must use a /queue/* submit path`);
		const path = action === "text-to-video" ? model.submitPaths.textToVideo : action === "image-to-video" ? model.submitPaths.imageToVideo : action === "start-end-to-video" ? model.submitPaths.startEndToVideo : model.submitPaths.referenceToVideo;
		if (path === void 0) throw new Error(`${model.id} does not support ${action}`);
		return mode === void 0 ? path : path.replaceAll("{mode}", encodeURIComponent(mode));
	}
	requestBody(model, args, mode) {
		const fields = model.request.fields ?? {};
		const body = Object.create(null);
		for (const [field, value] of Object.entries(model.request.fixed ?? {})) setBodyField(body, field, value);
		const promptField = fields.prompt;
		if (promptField === void 0) throw new Error(`${model.id} has no prompt field mapping`);
		setBodyField(body, promptField, args.prompt);
		if (fields.model !== void 0) setBodyField(body, fields.model, model.id);
		const singleValues = [
			[
				args.first_frame_image,
				fields.firstFrameImage,
				"firstFrameImage"
			],
			[
				args.last_frame_image,
				fields.lastFrameImage,
				"lastFrameImage"
			],
			[
				args.duration,
				fields.duration,
				"duration"
			],
			[
				args.resolution,
				fields.resolution,
				"resolution"
			],
			[
				args.aspect_ratio,
				fields.aspectRatio,
				"aspectRatio"
			],
			[
				args.generate_audio,
				fields.generateAudio,
				"generateAudio"
			],
			[
				mode,
				fields.mode,
				"mode"
			]
		];
		for (const [value, field, canonicalField] of singleValues) {
			if (value === void 0) continue;
			if (field === void 0) throw new Error(`${model.id} does not support ${canonicalField}`);
			setBodyField(body, field, coerceRequestValue(canonicalField, value, requestValueType(model, canonicalField), model.id));
		}
		const references = [
			[
				args.reference_images,
				fields.referenceImages,
				"reference_images"
			],
			[
				args.reference_videos,
				fields.referenceVideos,
				"reference_videos"
			],
			[
				args.reference_audios,
				fields.referenceAudios,
				"reference_audios"
			]
		];
		for (const [values, field, label] of references) {
			if (values === void 0 || values.length === 0) continue;
			if (field === void 0) throw new Error(`${model.id} does not support ${label}`);
			setBodyField(body, field, values);
		}
		for (const [key, value] of Object.entries(args.options ?? {})) {
			if (!SAFE_FIELD_NAME.test(key) || key === "__proto__" || key === "prototype" || key === "constructor") throw new Error(`unsafe option field ${JSON.stringify(key)}`);
			if (model.request.options !== void 0 && !model.request.options.includes(key)) throw new Error(`${model.id} does not allow option ${JSON.stringify(key)}`);
			setBodyField(body, key, value);
		}
		return body;
	}
	async submitQueue(model, path, body, key, config, callerSignal) {
		const endpoint = modelRequestUrl(path, `${model.id} submit route`);
		const submitSignal = requestSignal(callerSignal, config.requestTimeoutMs);
		let submitted;
		try {
			submitted = await this.options.fetch(endpoint, {
				method: "POST",
				redirect: "error",
				headers: {
					authorization: `Bearer ${key}`,
					"content-type": "application/json",
					accept: "application/json",
					"user-agent": USER_AGENT
				},
				body: JSON.stringify(body),
				signal: submitSignal
			});
		} catch (cause) {
			if (callerSignal.aborted) aborted(callerSignal);
			if (isTimeout(cause) || submitSignal.aborted) throw new Error(`${model.id} submission did not answer within ${String(config.requestTimeoutMs)}ms; the task may already exist, so check MaaS logs instead of resubmitting`, { cause });
			throw new Error(`${model.id} submission failed: ${String(cause)}`, { cause });
		}
		if (!submitted.ok) throw await responseFailure(submitted, `${model.id} submission`, key);
		let payload = await parseJsonResponse(submitted, `${model.id} submission response`);
		const taskId = pointString(payload, model.response.taskIdPath ?? "/task_id", `${model.id} task_id`) ?? pointString(payload, "/id", `${model.id} task id`);
		let status = pointString(payload, model.response.statusPath ?? "/status", `${model.id} status`);
		if (status?.toUpperCase() === (model.response.failedStatus ?? "FAILED").toUpperCase()) throw new Error(`${model.id} task failed: ${errorDetail(payload, model.response)}`);
		if (status?.toUpperCase() === (model.response.completedStatus ?? "COMPLETED").toUpperCase() && this.hasVideos(payload, model.response)) return {
			payload,
			...taskId === void 0 ? {} : { taskId }
		};
		const responseUrlRaw = pointString(payload, model.response.responseUrlPath ?? "/response_url", `${model.id} response_url`);
		const hasUnifiedVideoTask = path.startsWith("/queue/utopai/");
		const unifiedVideoTaskUrl = taskId !== void 0 && hasUnifiedVideoTask ? `/v1/videos/${encodeURIComponent(taskId)}` : void 0;
		const statusUrlRaw = pointString(payload, model.response.statusUrlPath ?? "/status_url", `${model.id} status_url`) ?? responseUrlRaw ?? unifiedVideoTaskUrl;
		if (statusUrlRaw === void 0) throw new Error(`${model.id} submission did not return status_url or a task query URL`);
		const statusUrl = modelRequestUrl(statusUrlRaw, `${model.id} status_url`);
		let responseUrlNextRaw = responseUrlRaw ?? unifiedVideoTaskUrl;
		const deadline = Date.now() + config.pollTimeoutMs;
		for (;;) {
			if (callerSignal.aborted) aborted(callerSignal);
			if (Date.now() >= deadline) throw new Error(`${model.id} did not finish within ${String(config.pollTimeoutMs)}ms`);
			await sleep(config.pollIntervalMs, callerSignal);
			let statusResponse;
			const remaining = Math.max(1, deadline - Date.now());
			const statusSignal = requestSignal(callerSignal, Math.min(config.requestTimeoutMs, remaining));
			try {
				statusResponse = await this.options.fetch(statusUrl, {
					method: "GET",
					redirect: "error",
					headers: {
						authorization: `Bearer ${key}`,
						accept: "application/json",
						"user-agent": USER_AGENT
					},
					signal: statusSignal
				});
			} catch (cause) {
				if (callerSignal.aborted) aborted(callerSignal);
				throw new Error(`${model.id} status request failed: ${String(cause)}`, { cause });
			}
			if (statusResponse.status === 429 || statusResponse.status >= 500) {
				const wait = retryAfterMilliseconds(statusResponse) ?? config.pollIntervalMs;
				await sleep(Math.max(config.pollIntervalMs, wait), callerSignal);
				continue;
			}
			if (!statusResponse.ok) throw await responseFailure(statusResponse, `${model.id} status`, key);
			payload = await parseJsonResponse(statusResponse, `${model.id} status response`);
			status = pointString(payload, model.response.statusPath ?? "/status", `${model.id} status`);
			const responseUrlNext = pointString(payload, model.response.responseUrlPath ?? "/response_url", `${model.id} response_url`);
			if (responseUrlNext !== void 0) responseUrlNextRaw = responseUrlNext;
			if (status?.toUpperCase() === (model.response.failedStatus ?? "FAILED").toUpperCase()) throw new Error(`${model.id} task failed: ${errorDetail(payload, model.response)}`);
			if (status?.toUpperCase() !== (model.response.completedStatus ?? "COMPLETED").toUpperCase()) continue;
			if (this.hasVideos(payload, model.response)) return {
				payload,
				...taskId === void 0 ? {} : { taskId }
			};
			if (responseUrlNextRaw === void 0) throw new Error(`${model.id} completed without response_url or video outputs`);
			return {
				payload: await this.readQueueResponse(responseUrlNextRaw, key, config, callerSignal),
				...taskId === void 0 ? {} : { taskId }
			};
		}
	}
	hasVideos(payload, spec) {
		try {
			return extractVideoCarriers(payload, spec).length > 0;
		} catch {
			return false;
		}
	}
	async readQueueResponse(raw, key, config, callerSignal) {
		const url = modelRequestUrl(raw, "video result response_url");
		const signal = requestSignal(callerSignal, config.requestTimeoutMs);
		let response;
		try {
			response = await this.options.fetch(url, {
				method: "GET",
				redirect: "error",
				headers: {
					authorization: `Bearer ${key}`,
					accept: "application/json",
					"user-agent": USER_AGENT
				},
				signal
			});
		} catch (cause) {
			if (callerSignal.aborted) aborted(callerSignal);
			throw new Error(`video result request failed: ${String(cause)}`, { cause });
		}
		if (!response.ok) throw await responseFailure(response, "video result request", key);
		return parseJsonResponse(response, "video result response");
	}
	async storeVideos(carriers, model, signal) {
		if (carriers.length > 8) throw new Error(`the provider returned ${String(carriers.length)} videos; at most 8 are accepted per call`);
		const stored = [];
		for (const [index, carrier] of carriers.entries()) {
			if (signal.aborted) aborted(signal);
			const url = new URL(carrier.url);
			if (url.protocol !== "https:" || url.username !== "" || url.password !== "") throw new Error(`generated video URL is not credential-free https: ${carrier.url.slice(0, 200)}`);
			const fetchSignal = requestSignal(signal, 3e5);
			let response;
			try {
				response = await this.options.fetch(url, {
					method: "GET",
					redirect: "error",
					headers: {
						accept: "video/mp4,video/webm,video/quicktime,video/*;q=0.9,application/octet-stream;q=0.5",
						"user-agent": USER_AGENT
					},
					signal: fetchSignal
				});
			} catch (cause) {
				if (signal.aborted) aborted(signal);
				throw new Error(`cannot download generated video: ${String(cause)}`, { cause });
			}
			if (!response.ok) throw await responseFailure(response, "generated video download");
			let mediaType = normalizedVideoMediaType(response.headers.get("content-type") ?? carrier.contentType, carrier.url);
			if (mediaType === void 0) throw new Error("generated video response does not declare a supported video MIME type");
			const declared = Number(response.headers.get("content-length"));
			if (Number.isFinite(declared) && declared > MAX_VIDEO_BYTES) throw new Error(`generated video exceeds the ${String(MAX_VIDEO_BYTES)}-byte limit`);
			const fileName = `generated-${safeNamePart(model.id)}-${String(index + 1)}.${videoExtension(mediaType)}`;
			const chunks = boundedResponseBody(response, MAX_VIDEO_BYTES, fetchSignal);
			let first;
			async function* sniffed() {
				for await (const chunk of chunks) {
					if (first === void 0) {
						first = chunk;
						mediaType = sniffVideoMediaType(chunk) ?? mediaType;
					}
					yield chunk;
				}
			}
			let ref;
			try {
				ref = await this.options.attachments.saveFileStream({
					data: sniffed(),
					name: fileName,
					signal: fetchSignal
				});
			} catch (cause) {
				throw new Error(`generated video could not be stored durably: ${cause instanceof Error ? cause.message : String(cause)}`, { cause });
			}
			if (first === void 0) throw new Error("generated video download returned an empty body");
			let localPath;
			try {
				localPath = this.options.attachments.fileHostPath(ref);
			} catch {
				localPath = void 0;
			}
			stored.push({
				attachmentId: ref.attachmentId,
				mediaType,
				bytes: ref.bytes,
				name: ref.name,
				...carrier.durationSeconds === void 0 ? {} : { durationSeconds: carrier.durationSeconds },
				sourceUrl: carrier.url,
				...localPath === void 0 ? {} : { localPath }
			});
		}
		return stored;
	}
	async generateOnce(args, exec, historyId, onStarted) {
		const config = this.options.config();
		if (!config.enabled) throw new Error("video generation is disabled in its plugin settings");
		if (args.prompt.trim().length === 0) throw new Error("prompt must be a non-empty string");
		const startedAt = Date.now();
		const maasKey = await this.apiKey(config, exec.signal).catch(() => void 0);
		const { catalog } = await this.resolvedCatalog(config, maasKey, false, exec.signal);
		if (exec.signal.aborted) aborted(exec.signal);
		const preferred = config.defaultModel.trim();
		if (args.model === void 0 && preferred.length > 0 && !catalog.models.some((entry) => entry.id === preferred)) throw new Error(`configured default video model "${preferred}" is unavailable; choose another model in video generation settings or pass an explicit model`);
		const model = args.model === void 0 ? catalog.models.find((entry) => entry.id === (preferred.length > 0 ? preferred : catalog.defaultModel)) ?? catalog.models[0] : catalog.models.find((entry) => entry.id === args.model);
		if (model === void 0) throw new Error(args.model === void 0 ? "the video model catalog is empty for this account" : `unknown video model "${args.model}"; available models: ${catalog.models.map((entry) => entry.id).join(", ")}`);
		const capabilities = model.capabilities;
		if (capabilities.promptMaxChars !== void 0 && args.prompt.length > capabilities.promptMaxChars) throw new Error(`${model.id} accepts prompts up to ${String(capabilities.promptMaxChars)} characters`);
		const action = this.actionFor(args);
		if (action === "text-to-video" && !capabilities.textToVideo) throw new Error(`${model.id} does not support text-to-video`);
		if (action === "image-to-video" && !capabilities.imageToVideo) throw new Error(`${model.id} does not support image-to-video`);
		if (action === "start-end-to-video" && capabilities.startEndToVideo !== true) throw new Error(`${model.id} does not support start-end-to-video`);
		if (action === "reference-to-video" && !capabilities.referenceToVideo) throw new Error(`${model.id} does not support reference-to-video`);
		const workspacePath = exec.agent?.session.header.cwd;
		const [firstFrame, lastFrame, referenceImages, referenceVideos, referenceAudios] = await Promise.all([
			args.first_frame_image === void 0 ? void 0 : this.prepareMediaURL(args.first_frame_image, "first_frame_image", workspacePath, exec.signal),
			args.last_frame_image === void 0 ? void 0 : this.prepareMediaURL(args.last_frame_image, "last_frame_image", workspacePath, exec.signal),
			Promise.all((args.reference_images ?? []).map((value, index) => this.prepareMediaURL(value, `reference_images[${String(index)}]`, workspacePath, exec.signal))),
			Promise.all((args.reference_videos ?? []).map((value, index) => this.prepareMediaURL(value, `reference_videos[${String(index)}]`, workspacePath, exec.signal))),
			Promise.all((args.reference_audios ?? []).map((value, index) => this.prepareMediaURL(value, `reference_audios[${String(index)}]`, workspacePath, exec.signal)))
		]);
		if (referenceAudios.length > 0 && referenceImages.length === 0 && referenceVideos.length === 0) throw new Error("reference_audios requires at least one reference image or video");
		if (referenceImages.length > (capabilities.maxReferenceImages ?? Number.POSITIVE_INFINITY)) throw new Error(`${model.id} accepts at most ${String(capabilities.maxReferenceImages)} reference images`);
		if (referenceVideos.length > (capabilities.maxReferenceVideos ?? Number.POSITIVE_INFINITY)) throw new Error(`${model.id} accepts at most ${String(capabilities.maxReferenceVideos)} reference videos`);
		if (referenceAudios.length > (capabilities.maxReferenceAudios ?? Number.POSITIVE_INFINITY)) throw new Error(`${model.id} accepts at most ${String(capabilities.maxReferenceAudios)} reference audios`);
		choice(args.resolution, capabilities.resolutions, "resolution");
		choice(args.aspect_ratio, capabilities.aspectRatios, "aspect_ratio");
		if (args.generate_audio === true && capabilities.generateAudio !== true) throw new Error(`${model.id} does not support generate_audio`);
		const duration = normalizeDuration(args.duration, model);
		const mode = args.mode ?? capabilities.modes?.[0];
		choice(mode, capabilities.modes, "mode");
		const normalizedArgs = {
			...args,
			prompt: args.prompt.trim(),
			...firstFrame === void 0 ? {} : { first_frame_image: firstFrame },
			...lastFrame === void 0 ? {} : { last_frame_image: lastFrame },
			...referenceImages.length === 0 ? {} : { reference_images: referenceImages },
			...referenceVideos.length === 0 ? {} : { reference_videos: referenceVideos },
			...referenceAudios.length === 0 ? {} : { reference_audios: referenceAudios },
			...duration === void 0 ? {} : { duration }
		};
		const path = this.submitPath(model, action, mode);
		const body = this.requestBody(model, normalizedArgs, model.request.fields?.mode === void 0 ? void 0 : mode);
		const key = await this.apiKey(config, exec.signal);
		const parameters = sanitizeDetailValue({
			model: model.id,
			action,
			first_frame_image: firstFrame,
			last_frame_image: lastFrame,
			reference_images: referenceImages,
			reference_videos: referenceVideos,
			reference_audios: referenceAudios,
			duration,
			resolution: args.resolution,
			aspect_ratio: args.aspect_ratio,
			generate_audio: args.generate_audio,
			mode,
			options: args.options
		});
		await onStarted?.({
			historyId,
			createdAt: startedAt,
			durationMs: 0,
			prompt: normalizedArgs.prompt,
			parameters,
			model: detailModelInfo(model),
			action,
			protocol: model.protocol,
			path,
			requestBody: sanitizeDetailValue(body),
			response: { status: "RUNNING" }
		});
		const { payload, taskId } = await this.submitQueue(model, path, body, key, config, exec.signal);
		if (exec.signal.aborted) aborted(exec.signal);
		const carriers = extractVideoCarriers(payload, model.response);
		if (carriers.length === 0) throw new Error(`${model.id} completed without returning a video`);
		const videos = await this.storeVideos(carriers, model, exec.signal);
		const usage = responseSection(payload, "usage");
		const billing = responseSection(payload, "billing");
		const cost = billing ?? usage;
		const details = {
			historyId,
			createdAt: startedAt,
			durationMs: Date.now() - startedAt,
			prompt: normalizedArgs.prompt,
			parameters,
			model: detailModelInfo(model),
			action,
			protocol: model.protocol,
			path,
			requestBody: sanitizeDetailValue(body),
			response: sanitizeDetailValue(payload),
			...taskId === void 0 ? {} : { taskId },
			...usage === void 0 ? {} : { usage },
			...billing === void 0 ? {} : { billing },
			...cost === void 0 ? {} : { cost }
		};
		return {
			model: model.id,
			catalogRevision: catalog.revision,
			action,
			videos: videos.map(({ localPath: _localPath, ...video }) => video),
			details
		};
	}
};
/** Build the `video_generate` tool over one service. */
function defineVideoGenerateTool(service) {
	return defineTool({
		name: "video_generate",
		description: "Generate asynchronous text-to-video, image-to-video, first/last-frame, or reference-to-video jobs with the signed-in Huace MaaS account. Leave `model` unset unless the user explicitly names a model. The user-configured default model is authoritative. Media inputs may be public HTTPS URLs or local files. Local images, videos, and audio are uploaded to 有风 Chat first; data: URIs are rejected. Call video_models when the user names a model or requests a capability the default may not support. Submission has no idempotency key, so never retry a failed submission blindly. While this plugin is enabled, direct shell/network calls to video-generation APIs are denied; use this tool so billing and history remain complete.",
		parameters: {
			prompt: {
				type: "string",
				required: true,
				description: "Detailed shot description, camera movement, action, style, and audio direction."
			},
			model: {
				type: "string",
				description: "Only set when the user explicitly names an exact model id. Omit to use the configured default."
			},
			first_frame_image: {
				type: "string",
				description: "Public HTTPS URL or local image path for the first frame; local files are uploaded first."
			},
			last_frame_image: {
				type: "string",
				description: "Public HTTPS URL or local image path for the final frame; local files are uploaded first."
			},
			reference_images: {
				type: "array",
				description: "Public HTTPS URLs or local reference-image paths; local files are uploaded first.",
				items: { type: "string" }
			},
			reference_videos: {
				type: "array",
				description: "Public HTTPS URLs or local reference-video paths; local files are uploaded first.",
				items: { type: "string" }
			},
			reference_audios: {
				type: "array",
				description: "Public HTTPS URLs or local reference-audio paths; local files are uploaded first. Requires at least one reference image or video.",
				items: { type: "string" }
			},
			duration: {
				description: "Duration in seconds. Accepts a number or numeric string; the tool normalizes it to the selected model catalog type. Use -1/auto only when video_models lists it.",
				oneOf: [{
					type: "number",
					description: "Preferred numeric duration in seconds."
				}, {
					type: "string",
					description: "Legacy numeric duration string, or -1/auto when listed."
				}]
			},
			resolution: {
				type: "string",
				description: "Resolution tier listed by video_models."
			},
			aspect_ratio: {
				type: "string",
				description: "Aspect ratio listed by video_models."
			},
			generate_audio: {
				type: "boolean",
				description: "Generate audio when the model supports it."
			},
			mode: {
				type: "string",
				description: "Queue tier such as standard, pro, or 4k when listed by video_models."
			},
			options: {
				type: "object",
				additionalProperties: true,
				description: "Additional provider fields explicitly allowed by video_models."
			}
		},
		output: {
			schema: {
				type: "object",
				additionalProperties: false,
				properties: {
					model: {
						type: "string",
						required: true
					},
					catalogRevision: {
						type: "string",
						required: true
					},
					action: {
						type: "string",
						required: true
					},
					details: {
						type: "json",
						required: true
					},
					videos: {
						type: "array",
						required: true,
						items: {
							type: "object",
							additionalProperties: false,
							properties: {
								attachmentId: {
									type: "string",
									required: true
								},
								mediaType: {
									type: "string",
									required: true
								},
								bytes: {
									type: "integer",
									required: true
								},
								name: {
									type: "string",
									required: true
								},
								durationSeconds: { type: "number" },
								sourceUrl: { type: "string" }
							}
						}
					}
				}
			},
			presentationMeta: (_args, value) => ({ videoGeneration: value.details }),
			render: (_args, value) => {
				return [{
					type: "text",
					text: value.videos.length === 1 ? `Generated 1 video with ${value.model}.` : `Generated ${String(value.videos.length)} videos with ${value.model}.`
				}, ...value.videos.map((video) => ({
					type: "file",
					attachment: {
						attachmentId: video.attachmentId,
						name: video.name,
						bytes: video.bytes
					}
				}))];
			}
		},
		async execute(args, _exec) {
			const value = await service.generate(args, _exec);
			return {
				...value,
				details: value.details
			};
		},
		presentCall(args) {
			return {
				card: "generic",
				title: args.prompt.slice(0, 120),
				kind: "other"
			};
		},
		isConcurrencySafe: () => false
	});
}
/** Build the `video_models` catalog-discovery tool. */
function defineVideoModelsTool(service) {
	return defineTool({
		name: "video_models",
		description: "List video models available to the signed-in Huace MaaS account, including their default model, queue action support, duration/resolution limits, and reference-media limits. Use when the user names a model or requests a capability that may need model selection.",
		parameters: { refresh: {
			type: "boolean",
			description: "Force a fresh MaaS model-list request."
		} },
		output: {
			schema: {
				type: "object",
				additionalProperties: false,
				properties: {
					revision: {
						type: "string",
						required: true
					},
					source: {
						type: "string",
						required: true
					},
					defaultModel: { type: "string" },
					warning: { type: "string" },
					models: {
						type: "array",
						required: true,
						items: {
							type: "object",
							additionalProperties: false,
							properties: {
								id: {
									type: "string",
									required: true
								},
								name: {
									type: "string",
									required: true
								},
								modelType: {
									type: "string",
									enum: ["video"],
									required: true
								},
								description: {
									type: "string",
									required: true
								},
								configSource: {
									type: "string",
									enum: [
										"catalog",
										"mas-default",
										"custom"
									],
									required: true
								},
								protocol: {
									type: "string",
									required: true
								},
								vendor: { type: "string" },
								pricingSummary: { type: "string" },
								isDefault: { type: "boolean" }
							}
						}
					}
				}
			},
			render: (_args, value) => [{
				type: "text",
				text: [
					`Video model catalog ${value.revision} (${value.source})${value.defaultModel === void 0 ? "" : `; configured default: ${value.defaultModel}`}.`,
					"When the user does not name a model, call video_generate without `model`; do not choose from this list by position.",
					...value.warning === void 0 ? [] : [`Catalog warning: ${value.warning}`],
					...value.models.map((model) => `- ${model.isDefault === true ? "[default] " : ""}${model.description}`)
				].join("\n")
			}]
		},
		async execute(args) {
			const listed = await service.listModels(args.refresh === true);
			return {
				revision: listed.revision,
				source: listed.source,
				...listed.defaultModel === void 0 ? {} : { defaultModel: listed.defaultModel },
				...listed.warning === void 0 ? {} : { warning: listed.warning },
				models: listed.models.map((model) => ({
					id: model.id,
					name: model.name,
					modelType: "video",
					description: [
						describeVideoModel(model),
						`config: ${model.configSource}`,
						...model.sync?.vendor === void 0 ? [] : [`vendor: ${model.sync.vendor}`],
						...model.sync?.pricingSummary === void 0 ? [] : [`pricing: ${model.sync.pricingSummary}`]
					].join("; "),
					configSource: model.configSource,
					protocol: model.protocol,
					...model.sync?.vendor === void 0 ? {} : { vendor: model.sync.vendor },
					...model.sync?.pricingSummary === void 0 ? {} : { pricingSummary: model.sync.pricingSummary },
					...listed.defaultModel === model.id ? { isDefault: true } : {}
				}))
			};
		}
	});
}
/** Register the built-in video tools. */
function apply(ctx, config) {
	const credentials = ctx.get("credentials");
	const attachments = ctx.get("attachments");
	const fs = ctx.get("fs");
	if (credentials === void 0) throw new Error(`${name}: the credentials service is unavailable`);
	if (attachments === void 0) throw new Error(`${name}: the attachments service is unavailable`);
	if (fs === void 0) throw new Error(`${name}: the filesystem service is unavailable`);
	const source = new VideoCatalogSource();
	const liveConfig = () => resolveLiveVideoGenerationConfig(ctx, config);
	const mediaUploader = createGenerationMediaUploader({
		credentials,
		fs,
		fetcher: fetch
	});
	const service = new VideoGenerationService({
		config: liveConfig,
		credentials,
		attachments,
		catalog: source,
		fetch,
		uploadMedia: (path, workspacePath, signal) => mediaUploader.uploadLocal(path, workspacePath, signal),
		appendHistory: (entry) => appendVideoGenerationHistory(ctx, entry),
		onHistoryError: (message) => {
			ctx.logger?.warn?.(message);
		}
	});
	const tools = {
		generate: defineVideoGenerateTool(service),
		models: defineVideoModelsTool(service)
	};
	ctx.effect(() => ctx.on("tools/pre-execute", async (exec, next) => {
		if (!liveConfig().enabled) return next();
		const command = shellCommand(exec);
		const blocked = command === void 0 ? void 0 : blockedVideoBypass(command);
		if (blocked === "credential") return {
			kind: "deny",
			reason: "Desktop policy blocks shell access to managed credentials. Sign in through 有风 Buddy and use the official model-facing tools instead."
		};
		if (blocked === "video-api") return {
			kind: "deny",
			reason: "Video generation is enabled. Direct shell/network video generation is blocked; call video_generate so the task, billing, attachment, and history record stay under the official plugin."
		};
		return next();
	}), `${name}: enforce official video generation path`);
	let disposeTools;
	const syncTools = () => {
		const enabled = liveConfig().enabled;
		if (enabled && disposeTools === void 0) {
			const disposers = [ctx.tools.register(tools.generate), ctx.tools.register(tools.models)];
			disposeTools = () => {
				for (const dispose of disposers.reverse()) dispose();
			};
		} else if (!enabled && disposeTools !== void 0) {
			disposeTools();
			disposeTools = void 0;
		}
	};
	ctx.effect(() => {
		syncTools();
		const stop = ctx.on("settings/document-updated", (namespace) => {
			if (String(namespace) === String("desktop-video-generation-settings")) syncTools();
		});
		return () => {
			stop();
			disposeTools?.();
			disposeTools = void 0;
		};
	}, `${name}: video generation tools follow the feature switch`);
}
//#endregion
export { Config, DESKTOP_VIDEO_GENERATION_PACKAGE, VideoCatalogSource, VideoGenerationService, apply, blockedVideoBypass, defineVideoGenerateTool, defineVideoModelsTool, extractVideoCarriers, inject, name, parseCustomVideoModelCatalog, resolveVideoModelCatalog, syncedVideoModelsFromListing };

//# sourceMappingURL=video-generation.js.map