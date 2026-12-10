import { n as HUACE_MAAS_BASE_URL } from "./huace-maas-contract-CPYgaPQA.js";
import { a as describeImageModel, d as DESKTOP_IMAGE_GENERATION_PLUGIN_ID, n as resolveLiveImageGenerationConfig, o as jsonPointer, t as Config, u as DESKTOP_IMAGE_GENERATION_PACKAGE } from "./image-generation-config-BjAA3yzv.js";
import { a as parseCustomImageModelCatalog, c as ImageCatalogSource, o as resolveImageModelCatalog, s as syncedImageModelsFromListing, t as appendImageGenerationHistory } from "./image-generation-history-store-EucksSgq.js";
import { t as createGenerationMediaUploader } from "./generation-media-upload-service-83FfAgvt.js";
import { credentialRef } from "@deepseek-ai/dsh-credentials";
import { randomUUID } from "node:crypto";
import { defineTool } from "@deepseek-ai/dsh-tools";
//#region src/image-generation.ts
/**
* Built-in model-facing image generation over the Huace MaaS account key.
*
* The tool itself owns only stable mechanics: catalog refresh, credential
* lookup, authenticated dispatch to a validated same-origin route, polling,
* image download, and durable attachment storage. Adding a model that speaks
* an already-supported protocol is a catalog edit, not a Desktop release.
*
* @module dsh-plugin-desktop/image-generation
*/
/** Stable plugin name and profile entry id. */
const name = DESKTOP_IMAGE_GENERATION_PLUGIN_ID;
/** Services required before either model-facing tool can register. */
const inject = [
	"tools",
	"credentials",
	"attachments",
	"fs",
	"settings"
];
const MAX_JSON_RESPONSE_BYTES = 8 * 1024 * 1024;
const MAX_ERROR_DETAIL_CHARS = 500;
const USER_AGENT = "wind-buddy-mobile";
const SAFE_FIELD_NAME = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,99}$/u;
/** Build one abort signal for a request-local deadline. */
function requestSignal(signal, timeoutMs) {
	const timeout = AbortSignal.timeout(timeoutMs);
	return signal === void 0 ? timeout : AbortSignal.any([signal, timeout]);
}
function aborted(signal) {
	throw signal.reason instanceof Error ? signal.reason : /* @__PURE__ */ new Error("image generation was cancelled");
}
function isTimeout(error) {
	return error instanceof Error && (error.name === "TimeoutError" || error.name === "AbortError");
}
/** Read a bounded response body without trusting Content-Length alone. */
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
	return "the image task failed without a provider error message";
}
function encodedMediaType(raw) {
	if (raw === "png" || raw === "image/png") return "image/png";
	if (raw === "jpg" || raw === "jpeg" || raw === "image/jpeg") return "image/jpeg";
	if (raw === "webp" || raw === "image/webp") return "image/webp";
	if (raw === "gif" || raw === "image/gif") return "image/gif";
}
function sniffMediaType(data) {
	if (data.length >= 8 && data[0] === 137 && data[1] === 80 && data[2] === 78 && data[3] === 71 && data[4] === 13 && data[5] === 10 && data[6] === 26 && data[7] === 10) return "image/png";
	if (data.length >= 3 && data[0] === 255 && data[1] === 216 && data[2] === 255) return "image/jpeg";
	if (data.length >= 6) {
		const ascii = new TextDecoder("ascii").decode(data.slice(0, 12));
		if (ascii.startsWith("GIF87a") || ascii.startsWith("GIF89a")) return "image/gif";
		if (ascii.startsWith("RIFF") && ascii.slice(8, 12) === "WEBP") return "image/webp";
	}
}
function extensionFor(mediaType) {
	if (mediaType === "image/png") return "png";
	if (mediaType === "image/jpeg") return "jpg";
	if (mediaType === "image/webp") return "webp";
	return "gif";
}
function safeNamePart(value) {
	return value.replace(/[^A-Za-z0-9._-]+/gu, "-").slice(0, 80);
}
function imageDataFromDataUri(value, maximum) {
	const match = /^data:([^;,]*)(;base64)?,([\s\S]*)$/u.exec(value);
	if (match !== null && match[2] !== ";base64") throw new Error("image data URI must use base64 encoding");
	const encoded = match === null ? value : match[3] ?? "";
	const data = Buffer.from(encoded, "base64");
	if (data.byteLength === 0) throw new Error("image payload contains no base64 bytes");
	if (data.byteLength > maximum) throw new Error(`image data exceeds the ${String(maximum)}-byte limit`);
	return {
		data: new Uint8Array(data),
		...match === null ? {} : encodedMediaType(match[1] ?? "") === void 0 ? {} : { mediaType: encodedMediaType(match[1] ?? "") }
	};
}
function retryAfterMilliseconds(response) {
	const value = response.headers.get("retry-after");
	if (value === null) return void 0;
	const seconds = Number(value);
	if (Number.isFinite(seconds) && seconds >= 0) return seconds * 1e3;
	const at = Date.parse(value);
	return Number.isFinite(at) ? Math.max(0, at - Date.now()) : void 0;
}
function sleep(milliseconds, signal) {
	return new Promise((resolve, reject) => {
		if (signal?.aborted === true) {
			reject(signal.reason instanceof Error ? signal.reason : /* @__PURE__ */ new Error("image generation was cancelled"));
			return;
		}
		const timer = setTimeout(() => {
			signal?.removeEventListener("abort", cancel);
			resolve();
		}, milliseconds);
		const cancel = () => {
			clearTimeout(timer);
			reject(signal?.reason instanceof Error ? signal.reason : /* @__PURE__ */ new Error("image generation was cancelled"));
		};
		signal?.addEventListener("abort", cancel, { once: true });
	});
}
function extractImageCarriers(payload, spec) {
	const outputs = jsonPointer(payload, spec.imagesPath);
	if (!Array.isArray(outputs)) throw new Error(`image response has no array at JSON Pointer ${spec.imagesPath}`);
	const carriers = [];
	for (const output of outputs) {
		if (typeof output === "string" && output.trim().length > 0) {
			if (output.startsWith("data:")) carriers.push({ base64: output });
			else carriers.push({ url: output });
			continue;
		}
		let matched = false;
		for (const field of spec.urlFields ?? []) {
			const value = jsonPointer(output, field);
			if (typeof value === "string" && value.trim().length > 0) {
				if (value.startsWith("data:")) carriers.push({ base64: value });
				else carriers.push({ url: value });
				matched = true;
				break;
			}
		}
		if (matched) continue;
		for (const field of spec.base64Fields ?? []) {
			const value = jsonPointer(output, field);
			if (typeof value === "string" && value.trim().length > 0) {
				carriers.push({ base64: value });
				matched = true;
				break;
			}
		}
	}
	return carriers;
}
function choice(value, allowed, label) {
	if (value !== void 0 && allowed !== void 0 && !allowed.includes(value)) throw new Error(`${label} must be one of: ${allowed.join(", ")}`);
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
function modelRequestUrl(model, raw, label) {
	const upstreamOrigin = "https://aigc-models.huacemedia.com";
	const proxy = new URL(HUACE_MAAS_BASE_URL);
	let source;
	try {
		source = new URL(raw, model.baseUrl ?? upstreamOrigin);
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
	if (url.protocol !== "https:" || url.origin !== proxy.origin || url.username !== "" || url.password !== "") throw new Error(`${label} must stay on the configured provider origin`);
	return url;
}
function sanitizeDetailValue(value, key = "", depth = 0) {
	if (depth > 12) return "<depth-limit>";
	if (value === null || typeof value === "boolean") return value;
	if (typeof value === "number") return Number.isFinite(value) ? value : String(value);
	if (typeof value === "string") {
		if (key === "b64_json") return `<base64:${String(value.length)} chars>`;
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
		modelType: "image",
		configSource: model.configSource,
		...vendor === void 0 ? {} : { vendor },
		...model.sync?.pricingSummary === void 0 ? {} : { pricingSummary: model.sync.pricingSummary }
	};
}
/** Keep the configured default first so model discovery cannot imply list-order precedence. */
function orderImageModelsByDefault(models, defaultModel) {
	if (defaultModel === void 0) return models;
	const index = models.findIndex((model) => model.id === defaultModel);
	if (index <= 0) return models;
	return [
		models[index],
		...models.slice(0, index),
		...models.slice(index + 1)
	];
}
/** Stateful dispatcher behind the two model-facing tools. */
var ImageGenerationService = class {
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
	async apiKey(config, signal, reference) {
		signal?.throwIfAborted();
		const configuredRef = reference ?? config.apiKeyEnv;
		let ref;
		try {
			ref = credentialRef(configuredRef);
		} catch (cause) {
			throw new Error(`the configured image-generation credential reference "${configuredRef}" is invalid`, { cause });
		}
		const resolved = await this.options.credentials.resolve(ref);
		signal?.throwIfAborted();
		if (resolved === void 0 || resolved.value.length === 0) throw new Error(`image generation has no credential for "${ref}"; sign in so the managed MaaS key is stored`);
		return resolved.value;
	}
	syncedModelsCache;
	async syncedModels(key, force, signal) {
		if (!force && this.syncedModelsCache?.key === key && Date.now() - this.syncedModelsCache.at < 6e4) return this.syncedModelsCache.models;
		let models;
		try {
			models = this.options.resolveSyncedImageModels === void 0 ? await this.fetchSyncedModels(key, signal) : await this.options.resolveSyncedImageModels(key, signal);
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
		if (!response.ok) throw await responseFailure(response, "MaaS image-model listing", key);
		return syncedImageModelsFromListing(await parseJsonResponse(response, "MaaS image-model listing"));
	}
	async resolvedCatalog(config, key, force, signal) {
		const custom = parseCustomImageModelCatalog(config.modelConfigJson);
		const synced = key === void 0 ? void 0 : await this.syncedModels(key, force, signal);
		let loaded;
		let catalog;
		if (synced !== void 0) {
			catalog = resolveImageModelCatalog(this.options.catalog.bundledCatalog(), synced, custom);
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
			catalog = resolveImageModelCatalog(loaded.catalog, void 0, custom);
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
		if (!config.enabled) throw new Error("image generation is disabled in its plugin settings");
		const key = await this.apiKey(config).catch(() => void 0);
		const { loaded, catalog } = await this.resolvedCatalog(config, key, force);
		const preferred = config.defaultModel.trim();
		const preferredAvailable = preferred.length > 0 && catalog.models.some((model) => model.id === preferred);
		const defaultModel = preferredAvailable ? preferred : catalog.defaultModel;
		const unavailableDefaultWarning = preferred.length > 0 && !preferredAvailable ? `configured default image model "${preferred}" is not available for this account` : void 0;
		const warning = [loaded.warning, unavailableDefaultWarning].filter((entry) => entry !== void 0).join("; ");
		return {
			revision: catalog.revision,
			source: loaded.source,
			...warning.length === 0 ? {} : { warning },
			...defaultModel === void 0 ? {} : { defaultModel },
			models: orderImageModelsByDefault(catalog.models, defaultModel)
		};
	}
	/** Generate and record one call, preserving the original failure when indexing fails. */
	async generate(args, exec) {
		const createdAt = Date.now();
		const historyId = randomUUID();
		let runningDetails;
		try {
			const value = await this.generateOnce(args, exec, async (details) => {
				runningDetails = details;
				await this.recordHistory({
					id: historyId,
					sessionId: exec.agent?.session.id ?? "",
					callId: exec.callId,
					status: "running",
					createdAt: details.createdAt,
					prompt: details.prompt,
					modelId: details.model.id,
					details,
					images: []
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
				details: value.details,
				images: value.images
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
				...failedDetails === void 0 ? {} : { details: failedDetails },
				images: [],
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
			this.options.onHistoryError?.(`image-generation history append failed: ${cause instanceof Error ? cause.message : String(cause)}`);
		}
	}
	async generateOnce(args, exec, onStarted) {
		const config = this.options.config();
		if (!config.enabled) throw new Error("image generation is disabled in its plugin settings");
		if (args.prompt.trim().length === 0) throw new Error("prompt must be a non-empty string");
		const startedAt = Date.now();
		const maasKey = await this.apiKey(config, exec.signal).catch(() => void 0);
		const { catalog } = await this.resolvedCatalog(config, maasKey, false, exec.signal);
		if (exec.signal.aborted) aborted(exec.signal);
		const preferred = config.defaultModel.trim();
		if (args.model === void 0 && preferred.length > 0 && !catalog.models.some((entry) => entry.id === preferred)) throw new Error(`configured default image model "${preferred}" is unavailable; choose another model in image generation settings or pass an explicit model`);
		const model = args.model === void 0 ? catalog.models.find((entry) => entry.id === (preferred.length > 0 ? preferred : catalog.defaultModel)) ?? catalog.models[0] : catalog.models.find((entry) => entry.id === args.model);
		if (model === void 0) throw new Error(args.model === void 0 ? "the image model catalog is empty for this account" : `unknown image model "${args.model}"; available models: ${catalog.models.map((entry) => entry.id).join(", ")}`);
		const key = await this.apiKey(config, exec.signal, model.apiKeyEnv);
		const capabilities = model.capabilities;
		const count = args.count ?? 1;
		if (!Number.isInteger(count) || count < 1 || count > capabilities.maxImages) throw new Error(`${model.id} accepts 1 to ${String(capabilities.maxImages)} images`);
		const references = args.reference_images ?? [];
		if (references.length > 0 && !capabilities.imageEditing) throw new Error(`${model.id} does not support reference images`);
		if (references.length > 0 && capabilities.referenceImages === void 0) throw new Error(`${model.id} does not declare reference-image support`);
		if (capabilities.referenceImages !== void 0 && references.length > capabilities.referenceImages.max) throw new Error(`${model.id} accepts at most ${String(capabilities.referenceImages.max)} reference images`);
		choice(args.size, capabilities.sizes, "size");
		choice(args.aspect_ratio, capabilities.aspectRatios, "aspect_ratio");
		choice(args.resolution, capabilities.resolutions, "resolution");
		choice(args.quality, capabilities.qualities, "quality");
		choice(args.output_format, capabilities.outputFormats, "output_format");
		choice(args.background, capabilities.backgrounds, "background");
		for (const [label, value] of [
			["size", args.size],
			["aspectRatio", args.aspect_ratio],
			["resolution", args.resolution],
			["quality", args.quality],
			["outputFormat", args.output_format],
			["background", args.background]
		]) if (value !== void 0 && model.request.fields?.[label] === void 0) throw new Error(`${model.id} does not support ${label}`);
		if (count > 1 && model.request.fields?.count === void 0) throw new Error(`${model.id} does not support requesting more than one image`);
		const referenceValues = await this.prepareReferences(references, model, exec);
		const path = references.length > 0 && model.editPath !== void 0 ? model.editPath : model.generatePath;
		const body = this.requestBody(model, args, count, referenceValues);
		await onStarted?.({
			createdAt: startedAt,
			durationMs: 0,
			prompt: args.prompt,
			parameters: sanitizeDetailValue({
				model: model.id,
				count,
				size: args.size,
				aspect_ratio: args.aspect_ratio,
				resolution: args.resolution,
				quality: args.quality,
				output_format: args.output_format,
				background: args.background,
				reference_images: references,
				options: args.options
			}),
			model: detailModelInfo(model),
			protocol: model.protocol,
			path,
			requestBody: sanitizeDetailValue(body),
			response: { status: "RUNNING" }
		});
		if (model.protocol !== "maas-queue" || !path.startsWith("/queue/")) throw new Error(`image generation requires an asynchronous /queue/* model route; ${model.id} is configured as ${model.protocol} ${path}`);
		const payload = await this.submitQueue(model, path, body, key, config, exec.signal);
		if (exec.signal.aborted) aborted(exec.signal);
		const carriers = extractImageCarriers(payload, model.response);
		if (carriers.length === 0) throw new Error(`${model.id} completed without returning an image`);
		const images = await this.storeImages(carriers, model, exec.signal);
		const usage = responseSection(payload, "usage");
		const billing = responseSection(payload, "billing");
		const cost = billing ?? usage;
		const details = {
			createdAt: startedAt,
			durationMs: Date.now() - startedAt,
			prompt: args.prompt,
			parameters: sanitizeDetailValue({
				model: model.id,
				count,
				size: args.size,
				aspect_ratio: args.aspect_ratio,
				resolution: args.resolution,
				quality: args.quality,
				output_format: args.output_format,
				background: args.background,
				reference_images: references,
				options: args.options
			}),
			model: detailModelInfo(model),
			protocol: model.protocol,
			path,
			requestBody: sanitizeDetailValue(body),
			response: sanitizeDetailValue(payload),
			...usage === void 0 ? {} : { usage },
			...billing === void 0 ? {} : { billing },
			...cost === void 0 ? {} : { cost }
		};
		return {
			model: model.id,
			catalogRevision: catalog.revision,
			images,
			details
		};
	}
	async prepareReferences(references, model, exec) {
		if (references.length === 0) return [];
		if (!(model.capabilities.referenceImages?.accepts ?? []).includes("https")) throw new Error(`${model.id} does not accept HTTPS reference images`);
		const cwd = exec.agent?.session.header.cwd;
		const values = [];
		for (const reference of references) {
			const trimmed = reference.trim();
			if (trimmed.length === 0) throw new Error("reference_images cannot contain an empty value");
			if (/^data:/iu.test(trimmed)) throw new Error("data URI reference images are not allowed; pass a local file or public HTTPS URL");
			if (/^https:\/\//iu.test(trimmed)) {
				values.push(trimmed);
				continue;
			}
			if (this.options.uploadMedia === void 0) throw new Error(`local reference image ${JSON.stringify(trimmed)} cannot be uploaded because the media uploader is unavailable`);
			let uploaded;
			try {
				uploaded = await this.options.uploadMedia(trimmed, cwd, exec.signal);
			} catch (cause) {
				throw new Error(`cannot upload reference image ${JSON.stringify(trimmed)}: ${cause instanceof Error ? cause.message : String(cause)}`, { cause });
			}
			if (!/^https:\/\//iu.test(uploaded)) throw new Error("reference image upload did not return a public HTTPS URL");
			values.push(uploaded);
		}
		return values;
	}
	requestBody(model, args, count, references) {
		const fields = model.request.fields ?? {};
		const body = Object.create(null);
		for (const [field, value] of Object.entries(model.request.fixed ?? {})) setBodyField(body, field, value);
		const promptField = fields.prompt;
		if (promptField === void 0) throw new Error(`${model.id} has no prompt field mapping`);
		setBodyField(body, promptField, args.prompt);
		if (fields.model !== void 0) setBodyField(body, fields.model, model.id);
		if (references.length > 0) {
			const referenceField = fields.referenceImages;
			if (referenceField === void 0) throw new Error(`${model.id} has no reference-image field mapping`);
			setBodyField(body, referenceField, references);
		}
		if (count > 1 || count === 1 && fields.count !== void 0) {
			if (fields.count !== void 0) setBodyField(body, fields.count, count);
		}
		const values = [
			[
				"size",
				args.size,
				fields.size
			],
			[
				"aspectRatio",
				args.aspect_ratio,
				fields.aspectRatio
			],
			[
				"resolution",
				args.resolution,
				fields.resolution
			],
			[
				"quality",
				args.quality,
				fields.quality
			],
			[
				"outputFormat",
				args.output_format,
				fields.outputFormat
			],
			[
				"background",
				args.background,
				fields.background
			]
		];
		for (const [, value, field] of values) if (value !== void 0 && field !== void 0) setBodyField(body, field, value);
		for (const [key, value] of Object.entries(args.options ?? {})) {
			if (!SAFE_FIELD_NAME.test(key) || key === "__proto__" || key === "prototype" || key === "constructor") throw new Error(`unsafe option field ${JSON.stringify(key)}`);
			if (model.request.options !== void 0 && !model.request.options.includes(key)) throw new Error(`${model.id} does not allow option ${JSON.stringify(key)}`);
			setBodyField(body, key, value);
		}
		return body;
	}
	async submitQueue(model, path, body, key, config, callerSignal) {
		const endpoint = modelRequestUrl(model, path, `${model.id} submit route`);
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
		let status = pointString(payload, model.response.statusPath ?? "/status", `${model.id} status`);
		if (status?.toUpperCase() === (model.response.failedStatus ?? "FAILED").toUpperCase()) throw new Error(`${model.id} task failed: ${errorDetail(payload, model.response)}`);
		if (status?.toUpperCase() === (model.response.completedStatus ?? "COMPLETED").toUpperCase() && this.hasImages(payload, model.response)) return payload;
		const statusUrlRaw = pointString(payload, model.response.statusUrlPath ?? "/status_url", `${model.id} status_url`);
		let responseUrlRaw = pointString(payload, model.response.responseUrlPath ?? "/response_url", `${model.id} response_url`);
		if (statusUrlRaw === void 0) {
			if (this.hasImages(payload, model.response)) return payload;
			throw new Error(`${model.id} submission did not return status_url`);
		}
		const statusUrl = modelRequestUrl(model, statusUrlRaw, `${model.id} status_url`);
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
			if (responseUrlNext !== void 0) responseUrlRaw = responseUrlNext;
			if (status?.toUpperCase() === (model.response.failedStatus ?? "FAILED").toUpperCase()) throw new Error(`${model.id} task failed: ${errorDetail(payload, model.response)}`);
			if (status?.toUpperCase() !== (model.response.completedStatus ?? "COMPLETED").toUpperCase()) continue;
			if (this.hasImages(payload, model.response)) return payload;
			if (responseUrlRaw === void 0) throw new Error(`${model.id} completed without response_url or images`);
			return this.readQueueResponse(model, responseUrlRaw, key, config, callerSignal);
		}
	}
	hasImages(payload, spec) {
		try {
			return extractImageCarriers(payload, spec).length > 0;
		} catch {
			return false;
		}
	}
	async readQueueResponse(model, raw, key, config, callerSignal) {
		const url = modelRequestUrl(model, raw, `${model.id} response_url`);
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
			throw new Error(`${model.id} result request failed: ${String(cause)}`, { cause });
		}
		if (!response.ok) throw await responseFailure(response, `${model.id} result request`, key);
		return parseJsonResponse(response, `${model.id} result response`);
	}
	async storeImages(carriers, model, signal) {
		const maxBytes = this.options.attachments.imageLimits.maxImageBytes;
		const maxMessageBytes = this.options.attachments.imageLimits.maxMessageImageBytes;
		const maxImages = this.options.attachments.imageLimits.maxImagesPerMessage;
		if (carriers.length > maxImages) throw new Error(`the provider returned ${String(carriers.length)} images; this deployment accepts at most ${String(maxImages)} per message`);
		const savedInputs = [];
		let totalBytes = 0;
		for (const [index, carrier] of carriers.entries()) {
			if (signal.aborted) aborted(signal);
			let data;
			let encodedType;
			if (carrier.base64 !== void 0) {
				const decoded = imageDataFromDataUri(carrier.base64, maxBytes);
				data = decoded.data;
				encodedType = decoded.mediaType;
			} else if (carrier.url !== void 0) {
				const url = new URL(carrier.url);
				if (url.protocol !== "https:" || url.username !== "" || url.password !== "") throw new Error(`generated image URL is not credential-free https: ${carrier.url.slice(0, 200)}`);
				const fetchSignal = requestSignal(signal, 12e4);
				let response;
				try {
					response = await this.options.fetch(url, {
						method: "GET",
						redirect: "error",
						headers: {
							accept: "image/png,image/jpeg,image/webp,image/gif",
							"user-agent": USER_AGENT
						},
						signal: fetchSignal
					});
				} catch (cause) {
					if (signal.aborted) aborted(signal);
					throw new Error(`cannot download generated image: ${String(cause)}`, { cause });
				}
				if (!response.ok) throw await responseFailure(response, "generated image download");
				data = await readLimitedBytes(response, maxBytes, "generated image");
				encodedType = encodedMediaType((response.headers.get("content-type") ?? "").split(";")[0]?.trim().toLowerCase() ?? "");
			} else throw new Error("provider returned an image with neither URL nor base64 data");
			totalBytes += data.byteLength;
			if (totalBytes > maxMessageBytes) throw new Error(`generated images exceed the ${String(maxMessageBytes)}-byte aggregate limit`);
			const mediaType = sniffMediaType(data) ?? encodedType;
			if (mediaType === void 0) throw new Error("generated image bytes are not PNG, JPEG, WebP, or GIF");
			savedInputs.push({
				data,
				mediaType,
				name: `generated-${safeNamePart(model.id)}-${String(index + 1)}.${extensionFor(mediaType)}`
			});
		}
		let refs;
		try {
			refs = await this.options.attachments.saveImages(savedInputs);
		} catch (cause) {
			throw new Error(`generated image could not be stored durably: ${cause instanceof Error ? cause.message : String(cause)}`, { cause });
		}
		return refs.map((ref) => ({
			attachmentId: ref.attachmentId,
			mediaType: ref.mediaType,
			bytes: ref.bytes,
			width: ref.width,
			height: ref.height,
			...ref.name === void 0 ? {} : { name: ref.name },
			...ref.originalDimensions === void 0 ? {} : { originalDimensions: ref.originalDimensions }
		}));
	}
};
/** Build the `image_generate` tool over one service. */
function defineImageGenerateTool(service) {
	return defineTool({
		name: "image_generate",
		description: "Generate or edit images with the signed-in Huace MaaS account. Leave `model` unset unless the user explicitly names a model or asks to compare an alternate model. The user-configured default model is authoritative; never choose a model merely because image_models lists it first. Call image_models only when the user names a model or when the configured default lacks a requested capability. Reference images may be public HTTPS URLs or local workspace paths. Local paths are uploaded to 有风 Chat first; data: URIs are rejected. Model-specific extras go in `options` only when image_models lists them.",
		parameters: {
			prompt: {
				type: "string",
				required: true,
				description: "Detailed positive prompt describing the desired image."
			},
			model: {
				type: "string",
				description: "Only set when the user explicitly names an exact model id. Omit to use the user-configured default; do not choose from image_models or list order."
			},
			reference_images: {
				type: "array",
				description: "Reference/editing images. Use public HTTPS URLs or local image paths; local files are uploaded before the queue request and data: URIs are rejected.",
				items: { type: "string" }
			},
			count: {
				type: "integer",
				description: "Number of output images when the selected model supports more than one."
			},
			size: {
				type: "string",
				description: "Model-specific size or resolution preset, as listed by image_models."
			},
			aspect_ratio: {
				type: "string",
				description: "Model-specific aspect ratio, as listed by image_models."
			},
			resolution: {
				type: "string",
				description: "Model-specific resolution tier, as listed by image_models."
			},
			quality: {
				type: "string",
				description: "Model-specific quality tier, as listed by image_models."
			},
			output_format: {
				type: "string",
				description: "Model-specific output format, as listed by image_models."
			},
			background: {
				type: "string",
				description: "Model-specific background mode, as listed by image_models."
			},
			options: {
				type: "object",
				additionalProperties: true,
				description: "Additional provider fields explicitly allowed by image_models for the selected model."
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
					details: {
						type: "json",
						required: true
					},
					images: {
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
									enum: [
										"image/png",
										"image/jpeg",
										"image/webp",
										"image/gif"
									],
									required: true
								},
								bytes: {
									type: "integer",
									required: true
								},
								width: {
									type: "integer",
									required: true
								},
								height: {
									type: "integer",
									required: true
								},
								name: { type: "string" },
								originalDimensions: {
									type: "object",
									additionalProperties: false,
									properties: {
										width: {
											type: "integer",
											required: true
										},
										height: {
											type: "integer",
											required: true
										}
									}
								}
							}
						}
					}
				}
			},
			presentationMeta: (_args, value) => ({ imageGeneration: value.details }),
			render: (_args, value) => {
				return [{
					type: "text",
					text: value.images.length === 1 ? `Generated 1 image with ${value.model}.` : `Generated ${String(value.images.length)} images with ${value.model}.`
				}, ...value.images.map((image) => ({
					type: "image",
					attachment: {
						attachmentId: image.attachmentId,
						mediaType: image.mediaType,
						bytes: image.bytes,
						width: image.width,
						height: image.height,
						...image.name === void 0 ? {} : { name: image.name },
						...image.originalDimensions === void 0 ? {} : { originalDimensions: image.originalDimensions }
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
		isConcurrencySafe: () => true
	});
}
/** Build the `image_models` discovery tool over one service. */
function defineImageModelsTool(service) {
	return defineTool({
		name: "image_models",
		description: "List the current remote image-model catalog, including the configured default, protocol, media capabilities, and allowed request values. The configured default is returned first and marked isDefault. Use this only when the user names a model, requests a special size/ratio/quality, or needs image editing.",
		parameters: { refresh: {
			type: "boolean",
			description: "Force a remote catalog refresh instead of using the short-lived cache."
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
						enum: [
							"mas",
							"remote",
							"last-known-good",
							"bundled"
						],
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
								protocol: {
									type: "string",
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
								modelType: {
									type: "string",
									enum: ["image"],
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
					`Image model catalog ${value.revision} (${value.source})${value.defaultModel === void 0 ? "" : `; configured default: ${value.defaultModel}`}.`,
					"When the user does not explicitly name a model, call image_generate without `model`; do not select a model from this list.",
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
					protocol: model.protocol,
					description: [
						describeImageModel(model),
						`config: ${model.configSource}`,
						...model.sync?.vendor === void 0 ? [] : [`vendor: ${model.sync.vendor}`],
						...model.sync?.pricingSummary === void 0 ? [] : [`pricing: ${model.sync.pricingSummary}`]
					].join("; "),
					configSource: model.configSource,
					modelType: "image",
					...model.sync?.vendor === void 0 ? {} : { vendor: model.sync.vendor },
					...model.sync?.pricingSummary === void 0 ? {} : { pricingSummary: model.sync.pricingSummary },
					...listed.defaultModel === model.id ? { isDefault: true } : {}
				}))
			};
		}
	});
}
/**
* Register the built-in image tools.
* @param ctx - agent-plane context carrying the model-facing tool registry.
* @param config - live settings row.
*/
function apply(ctx, config) {
	const credentials = ctx.get("credentials");
	const attachments = ctx.get("attachments");
	const fs = ctx.get("fs");
	if (credentials === void 0) throw new Error(`${name}: the credentials service is unavailable`);
	if (attachments === void 0) throw new Error(`${name}: the attachments service is unavailable`);
	if (fs === void 0) throw new Error(`${name}: the filesystem service is unavailable`);
	const source = new ImageCatalogSource();
	const liveConfig = () => resolveLiveImageGenerationConfig(ctx, config);
	const mediaUploader = createGenerationMediaUploader({
		credentials,
		fs,
		fetcher: fetch
	});
	const service = new ImageGenerationService({
		config: liveConfig,
		credentials,
		attachments,
		fs,
		catalog: source,
		fetch,
		uploadMedia: (path, workspacePath, signal) => mediaUploader.uploadLocal(path, workspacePath, signal),
		appendHistory: (entry) => appendImageGenerationHistory(ctx, entry),
		onHistoryError: (message) => {
			ctx.logger?.warn?.(message);
		}
	});
	const tools = {
		generate: defineImageGenerateTool(service),
		models: defineImageModelsTool(service)
	};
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
			if (String(namespace) === String("desktop-image-generation-settings")) syncTools();
		});
		return () => {
			stop();
			disposeTools?.();
			disposeTools = void 0;
		};
	}, `${name}: image generation tools follow the feature switch`);
}
//#endregion
export { Config, DESKTOP_IMAGE_GENERATION_PACKAGE, ImageCatalogSource, ImageGenerationService, apply, defineImageGenerateTool, defineImageModelsTool, inject, name, orderImageModelsByDefault, parseCustomImageModelCatalog, resolveImageModelCatalog, syncedImageModelsFromListing };

//# sourceMappingURL=image-generation.js.map