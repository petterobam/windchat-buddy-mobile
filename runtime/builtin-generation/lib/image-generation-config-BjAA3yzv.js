import { t as HUACE_MAAS_API_KEY_REF } from "./huace-maas-contract-CPYgaPQA.js";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import z from "@deepseek-ai/schemastery";
import { resolveDshHome } from "@deepseek-ai/dsh-home-paths";
import { mkdir, readFile } from "node:fs/promises";
import { writeFileAtomic } from "@deepseek-ai/dsh-atomic-write";
//#region src/image-generation-contract.ts
/** Agent-preset entry id; also the settings namespace the Plugins card edits. */
const DESKTOP_IMAGE_GENERATION_PLUGIN_ID = "desktop-image-generation";
/** Always-composed host settings row; owns the feature switch outside any Session. */
const DESKTOP_IMAGE_GENERATION_SETTINGS_NAMESPACE = "desktop-image-generation-settings";
/** Package export named by the preset row. */
const DESKTOP_IMAGE_GENERATION_PACKAGE = "dsh-plugin-desktop/image-generation";
/** Same-origin route returning synced image models and their effective config. */
const HUACE_MAAS_IMAGE_MODELS_PATH = "/aigc-maas/image-models";
/** Same-origin route serving the profile-wide generated-image history. */
const IMAGE_GENERATION_HISTORY_PATH = "/aigc-maas/image-generation/history";
/** Same-origin route serving one attachment referenced by a history record. */
const IMAGE_GENERATION_HISTORY_ASSET_PATH = "/aigc-maas/image-generation/history-asset";
//#endregion
//#region src/image-generation-preferences.ts
/** Durable per-user image-generation preferences stored outside the disposable profile. */
const FILE_NAME = "image-generation.json";
const FILE_MODE = 384;
const DIRECTORY_MODE = 448;
const MAX_MODEL_ID_LENGTH = 512;
/** Resolve the fixed personal preference file under the active Harness home. */
function imageGenerationPreferencesPath(home = resolveDshHome()) {
	return join(home, FILE_NAME);
}
function normalize(value) {
	if (value === null || typeof value !== "object" || Array.isArray(value)) return void 0;
	const source = value;
	const enabled = typeof source.enabled === "boolean" ? source.enabled : void 0;
	const configuredModel = typeof source.defaultModel === "string" && source.defaultModel.length <= MAX_MODEL_ID_LENGTH ? source.defaultModel.trim() : void 0;
	const defaultModel = source.version === 2 || configuredModel !== "openai/gpt-image-2" ? configuredModel : "pai-image";
	const updatedAt = typeof source.updatedAt === "number" && Number.isSafeInteger(source.updatedAt) && source.updatedAt > 0 ? source.updatedAt : void 0;
	if (enabled === void 0 && defaultModel === void 0) return void 0;
	return {
		version: 2,
		...enabled === void 0 ? {} : { enabled },
		...defaultModel === void 0 ? {} : { defaultModel },
		...updatedAt === void 0 ? {} : { updatedAt }
	};
}
/** Read personal preferences; a missing or malformed file is treated as unset. */
async function readImageGenerationPreferences(home = resolveDshHome()) {
	try {
		return normalize(JSON.parse(await readFile(imageGenerationPreferencesPath(home), "utf8")));
	} catch {
		return;
	}
}
/** Synchronous read used by the live tool-config resolver on the hot path. */
function readImageGenerationPreferencesSync(home = resolveDshHome()) {
	try {
		return normalize(JSON.parse(readFileSync(imageGenerationPreferencesPath(home), "utf8")));
	} catch {
		return;
	}
}
/** Atomically persist personal preferences with owner-only permissions. */
async function writeImageGenerationPreferences(preferences, home = resolveDshHome()) {
	const path = imageGenerationPreferencesPath(home);
	await mkdir(dirname(path), {
		recursive: true,
		mode: DIRECTORY_MODE
	});
	const normalized = normalize(preferences) ?? { version: 2 };
	await writeFileAtomic(path, `${JSON.stringify({
		...normalized,
		updatedAt: Date.now()
	}, null, 2)}\n`, { mode: FILE_MODE });
}
/**
* Fixed public location operators update to add image models without shipping
* a new Desktop build. The plugin settings card can override it per profile.
*/
const DEFAULT_IMAGE_MODEL_MANIFEST_URL = "https://aigc-oss.huacemedia.com/upload/wind-chat/image-models.json";
/** Hard ceiling for the remote catalog; it is configuration, not bulk data. */
const IMAGE_MODEL_MANIFEST_MAX_BYTES = 512 * 1024;
/** Supported invocation protocols. Adding one is a plugin release. */
const IMAGE_MODEL_PROTOCOLS = ["maas-queue"];
/** Canonical request fields a catalog can map onto provider-specific JSON keys. */
const IMAGE_REQUEST_FIELDS = [
	"model",
	"prompt",
	"referenceImages",
	"count",
	"size",
	"aspectRatio",
	"resolution",
	"quality",
	"outputFormat",
	"background"
];
/** Reference-image transport accepted by one model. */
const IMAGE_REFERENCE_KINDS = ["https"];
const MODEL_ID = /^[A-Za-z0-9][A-Za-z0-9._:/@+-]{0,199}$/u;
const FIELD_NAME = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,99}$/u;
const MAX_MODELS = 200;
const MAX_OPTION_FIELDS = 64;
const MAX_ENUM_VALUES = 64;
const MAX_NOTES_LENGTH = 2e3;
function record(value, label) {
	if (value === null || typeof value !== "object" || Array.isArray(value)) throw new Error(`${label} must be a JSON object`);
	return value;
}
function text(value, label, maximum = 256) {
	if (typeof value !== "string" || value.trim().length === 0) throw new Error(`${label} must be a non-empty string`);
	const normalized = value.trim();
	if (normalized.length > maximum) throw new Error(`${label} exceeds ${String(maximum)} characters`);
	return normalized;
}
function optionalText(value, label, maximum = 256) {
	return value === void 0 ? void 0 : text(value, label, maximum);
}
function positiveInteger(value, label, maximum) {
	if (typeof value !== "number" || !Number.isSafeInteger(value) || value < 1 || value > maximum) throw new Error(`${label} must be an integer from 1 to ${String(maximum)}`);
	return value;
}
function stringArray(value, label) {
	if (value === void 0) return void 0;
	if (!Array.isArray(value) || value.length === 0 || value.length > MAX_ENUM_VALUES) throw new Error(`${label} must be a non-empty array with at most ${String(MAX_ENUM_VALUES)} entries`);
	const result = value.map((entry, index) => text(entry, `${label}[${String(index)}]`, 128));
	if (new Set(result).size !== result.length) throw new Error(`${label} contains duplicate values`);
	return Object.freeze(result);
}
function jsonValue(value, label, depth = 0) {
	if (depth > 8) throw new Error(`${label} exceeds the maximum JSON nesting depth`);
	if (value === null || typeof value === "string" || typeof value === "boolean") return value;
	if (typeof value === "number") {
		if (!Number.isFinite(value)) throw new Error(`${label} must contain finite numbers`);
		return value;
	}
	if (Array.isArray(value)) {
		if (value.length > 128) throw new Error(`${label} contains too many array entries`);
		return Object.freeze(value.map((entry, index) => jsonValue(entry, `${label}[${String(index)}]`, depth + 1)));
	}
	const source = record(value, label);
	const entries = Object.entries(source);
	if (entries.length > 128) throw new Error(`${label} contains too many object entries`);
	const result = {};
	for (const [key, entry] of entries) {
		if (!FIELD_NAME.test(key)) throw new Error(`${label} has an unsafe field name ${JSON.stringify(key)}`);
		result[key] = jsonValue(entry, `${label}.${key}`, depth + 1);
	}
	return Object.freeze(result);
}
function fieldName(value, label) {
	const normalized = text(value, label, 100);
	if (!FIELD_NAME.test(normalized)) throw new Error(`${label} must be a JSON field name`);
	return normalized;
}
/** Provider request can map to a flat field or a nested JSON Pointer in the body. */
function requestPath(value, label) {
	if (typeof value === "string" && value.startsWith("/")) {
		const path = pointer(value, label);
		for (const segment of path.split("/").slice(1)) if (!FIELD_NAME.test(segment) || segment === "__proto__" || segment === "prototype" || segment === "constructor") throw new Error(`${label} has an unsafe JSON Pointer segment ${JSON.stringify(segment)}`);
		return path;
	}
	return fieldName(value, label);
}
function providerRequestPath(value, label, baseUrl) {
	const raw = text(value, label, 2048);
	let url;
	try {
		url = new URL(raw, baseUrl);
	} catch (cause) {
		throw new Error(`${label} must be a URL or an absolute path`, { cause });
	}
	if (url.protocol !== "https:") throw new Error(`${label} must use HTTPS`);
	if (url.origin !== new URL(baseUrl).origin) throw new Error(`${label} must stay on the configured provider origin`);
	if (url.username !== "" || url.password !== "") throw new Error(`${label} must not contain credentials`);
	return `${url.pathname}${url.search}`;
}
function optionalProviderBaseUrl(value, label) {
	if (value === void 0) return void 0;
	const raw = text(value, label, 2048);
	let url;
	try {
		url = new URL(raw);
	} catch (cause) {
		throw new Error(`${label} must be an absolute HTTPS URL`, { cause });
	}
	if (url.protocol !== "https:" || url.username !== "" || url.password !== "" || url.search !== "" || url.hash !== "") throw new Error(`${label} must be a credential-free HTTPS origin without query or fragment`);
	return url.href.replace(/\/$/u, "");
}
function optionalCredentialRef(value, label) {
	if (value === void 0) return void 0;
	const ref = text(value, label, 200);
	if (!/^[A-Za-z_][A-Za-z0-9_]*$/u.test(ref)) throw new Error(`${label} is not a valid credential reference`);
	return ref;
}
function pointer(value, label, optional = false) {
	if (value === void 0 && optional) return void 0;
	if (typeof value !== "string" || value !== "" && !value.startsWith("/")) throw new Error(`${label} must be a JSON Pointer such as /result/outputs`);
	if (value.length > 512) throw new Error(`${label} exceeds 512 characters`);
	for (const segment of value.split("/").slice(1)) if (/~(?:[^01]|$)/u.test(segment)) throw new Error(`${label} contains an invalid JSON Pointer escape`);
	return value;
}
function pointerArray(value, label) {
	if (value === void 0) return void 0;
	if (!Array.isArray(value) || value.length === 0 || value.length > 16) throw new Error(`${label} must be a non-empty array with at most 16 pointers`);
	return Object.freeze(value.map((entry, index) => pointer(entry, `${label}[${String(index)}]`)));
}
function protocol(value, label) {
	if (typeof value !== "string" || !IMAGE_MODEL_PROTOCOLS.includes(value)) throw new Error(`${label} must be one of ${IMAGE_MODEL_PROTOCOLS.join(", ")}`);
	return value;
}
function requestSpec(value, label) {
	const source = record(value, label);
	const rawFields = source.fields === void 0 ? {} : record(source.fields, `${label}.fields`);
	const fields = {};
	for (const [key, rawField] of Object.entries(rawFields)) {
		if (!IMAGE_REQUEST_FIELDS.includes(key)) throw new Error(`${label}.fields has unknown canonical field ${JSON.stringify(key)}`);
		fields[key] = requestPath(rawField, `${label}.fields.${key}`);
	}
	const fixed = source.fixed === void 0 ? void 0 : record(jsonValue(source.fixed, `${label}.fixed`), `${label}.fixed`);
	const options = source.options === void 0 ? void 0 : (() => {
		if (!Array.isArray(source.options) || source.options.length > MAX_OPTION_FIELDS) throw new Error(`${label}.options must be an array with at most ${String(MAX_OPTION_FIELDS)} entries`);
		const names = source.options.map((entry, index) => fieldName(entry, `${label}.options[${String(index)}]`));
		if (new Set(names).size !== names.length) throw new Error(`${label}.options contains duplicates`);
		return Object.freeze(names);
	})();
	return Object.freeze({
		...Object.keys(fields).length === 0 ? {} : { fields: Object.freeze(fields) },
		...fixed === void 0 ? {} : { fixed: Object.freeze(fixed) },
		...options === void 0 ? {} : { options }
	});
}
function capabilities(value, label) {
	const source = record(value, label);
	if (typeof source.textToImage !== "boolean") throw new Error(`${label}.textToImage must be boolean`);
	if (typeof source.imageEditing !== "boolean") throw new Error(`${label}.imageEditing must be boolean`);
	const maxImages = positiveInteger(source.maxImages, `${label}.maxImages`, 16);
	let referenceImages;
	if (source.referenceImages !== void 0) {
		const references = record(source.referenceImages, `${label}.referenceImages`);
		const max = positiveInteger(references.max, `${label}.referenceImages.max`, 16);
		if (!Array.isArray(references.accepts) || references.accepts.length === 0) throw new Error(`${label}.referenceImages.accepts must be a non-empty array`);
		const accepts = references.accepts.map((entry, index) => {
			if (typeof entry !== "string" || !IMAGE_REFERENCE_KINDS.includes(entry)) throw new Error(`${label}.referenceImages.accepts[${String(index)}] must be https or data-uri`);
			return entry;
		});
		if (new Set(accepts).size !== accepts.length) throw new Error(`${label}.referenceImages.accepts contains duplicates`);
		referenceImages = Object.freeze({
			max,
			accepts: Object.freeze(accepts)
		});
	}
	const sizes = stringArray(source.sizes, `${label}.sizes`);
	const aspectRatios = stringArray(source.aspectRatios, `${label}.aspectRatios`);
	const resolutions = stringArray(source.resolutions, `${label}.resolutions`);
	const qualities = stringArray(source.qualities, `${label}.qualities`);
	const outputFormats = stringArray(source.outputFormats, `${label}.outputFormats`);
	const backgrounds = stringArray(source.backgrounds, `${label}.backgrounds`);
	return Object.freeze({
		textToImage: source.textToImage,
		imageEditing: source.imageEditing,
		maxImages,
		...referenceImages === void 0 ? {} : { referenceImages },
		...sizes === void 0 ? {} : { sizes },
		...aspectRatios === void 0 ? {} : { aspectRatios },
		...resolutions === void 0 ? {} : { resolutions },
		...qualities === void 0 ? {} : { qualities },
		...outputFormats === void 0 ? {} : { outputFormats },
		...backgrounds === void 0 ? {} : { backgrounds }
	});
}
function responseSpec(value, label) {
	const source = record(value, label);
	const imagesPath = pointer(source.imagesPath, `${label}.imagesPath`);
	const urlFields = pointerArray(source.urlFields, `${label}.urlFields`);
	const base64Fields = pointerArray(source.base64Fields, `${label}.base64Fields`);
	if (urlFields === void 0 && base64Fields === void 0) throw new Error(`${label} must declare urlFields, base64Fields, or both`);
	return Object.freeze({
		imagesPath,
		...urlFields === void 0 ? {} : { urlFields },
		...base64Fields === void 0 ? {} : { base64Fields },
		...pointer(source.statusPath, `${label}.statusPath`, true) === void 0 ? {} : { statusPath: pointer(source.statusPath, `${label}.statusPath`, true) },
		...pointer(source.taskIdPath, `${label}.taskIdPath`, true) === void 0 ? {} : { taskIdPath: pointer(source.taskIdPath, `${label}.taskIdPath`, true) },
		...pointer(source.statusUrlPath, `${label}.statusUrlPath`, true) === void 0 ? {} : { statusUrlPath: pointer(source.statusUrlPath, `${label}.statusUrlPath`, true) },
		...pointer(source.responseUrlPath, `${label}.responseUrlPath`, true) === void 0 ? {} : { responseUrlPath: pointer(source.responseUrlPath, `${label}.responseUrlPath`, true) },
		...optionalText(source.completedStatus, `${label}.completedStatus`, 64) === void 0 ? {} : { completedStatus: optionalText(source.completedStatus, `${label}.completedStatus`, 64) },
		...optionalText(source.failedStatus, `${label}.failedStatus`, 64) === void 0 ? {} : { failedStatus: optionalText(source.failedStatus, `${label}.failedStatus`, 64) },
		...pointer(source.errorPath, `${label}.errorPath`, true) === void 0 ? {} : { errorPath: pointer(source.errorPath, `${label}.errorPath`, true) }
	});
}
function model(value, index) {
	const label = `models[${String(index)}]`;
	const source = record(value, label);
	const id = text(source.id, `${label}.id`, 200);
	if (!MODEL_ID.test(id)) throw new Error(`${label}.id contains unsupported characters`);
	const baseUrl = optionalProviderBaseUrl(source.baseUrl, `${label}.baseUrl`);
	const providerBase = baseUrl ?? "https://aigc-models.huacemedia.com";
	const definition = {
		id,
		name: text(source.name, `${label}.name`, 120),
		...optionalText(source.vendor, `${label}.vendor`, 120) === void 0 ? {} : { vendor: optionalText(source.vendor, `${label}.vendor`, 120) },
		protocol: protocol(source.protocol, `${label}.protocol`),
		...baseUrl === void 0 ? {} : { baseUrl },
		...optionalCredentialRef(source.apiKeyEnv, `${label}.apiKeyEnv`) === void 0 ? {} : { apiKeyEnv: optionalCredentialRef(source.apiKeyEnv, `${label}.apiKeyEnv`) },
		generatePath: providerRequestPath(source.generatePath, `${label}.generatePath`, providerBase),
		...source.editPath === void 0 ? {} : { editPath: providerRequestPath(source.editPath, `${label}.editPath`, providerBase) },
		request: requestSpec(source.request, `${label}.request`),
		capabilities: capabilities(source.capabilities, `${label}.capabilities`),
		response: responseSpec(source.response, `${label}.response`),
		...optionalText(source.notes, `${label}.notes`, MAX_NOTES_LENGTH) === void 0 ? {} : { notes: optionalText(source.notes, `${label}.notes`, MAX_NOTES_LENGTH) }
	};
	if (!definition.capabilities.textToImage && !definition.capabilities.imageEditing) throw new Error(`${label} advertises neither text-to-image nor image-editing`);
	if (definition.request.fields?.prompt === void 0) throw new Error(`${label} has no prompt field mapping`);
	if (!definition.generatePath.startsWith("/queue/")) throw new Error(`${label}.generatePath must start with /queue/`);
	if (definition.editPath !== void 0 && !definition.editPath.startsWith("/queue/")) throw new Error(`${label}.editPath must start with /queue/`);
	if (definition.capabilities.imageEditing && (definition.capabilities.referenceImages === void 0 || definition.request.fields?.referenceImages === void 0)) throw new Error(`${label} advertises image editing without a reference-image field`);
	if (definition.capabilities.referenceImages !== void 0 && !definition.capabilities.imageEditing) throw new Error(`${label} declares reference images without imageEditing`);
	for (const [capability, field, mapped] of [
		[
			"sizes",
			"size",
			definition.capabilities.sizes !== void 0
		],
		[
			"aspectRatios",
			"aspectRatio",
			definition.capabilities.aspectRatios !== void 0
		],
		[
			"resolutions",
			"resolution",
			definition.capabilities.resolutions !== void 0
		],
		[
			"qualities",
			"quality",
			definition.capabilities.qualities !== void 0
		],
		[
			"outputFormats",
			"outputFormat",
			definition.capabilities.outputFormats !== void 0
		],
		[
			"backgrounds",
			"background",
			definition.capabilities.backgrounds !== void 0
		]
	]) if (mapped && definition.request.fields?.[field] === void 0) throw new Error(`${label} advertises ${capability} without a request field mapping`);
	return Object.freeze(definition);
}
/**
* Validate one parsed remote, bundled, or custom catalog. This is a security
* boundary: routes must stay on the entry's configured HTTPS origin, and no
* catalog value becomes executable code.
* @param value - untrusted parsed JSON.
* @returns a deeply frozen catalog.
*/
function parseImageModelCatalog(value) {
	const source = record(value, "image model catalog");
	if (source.schemaVersion !== 1) throw new Error(`image model catalog schemaVersion must be ${String(1)}`);
	if (!Array.isArray(source.models) || source.models.length > MAX_MODELS) throw new Error(`image model catalog.models must be an array with at most ${String(MAX_MODELS)} entries`);
	const models = source.models.map(model);
	const ids = new Set(models.map((entry) => entry.id));
	if (ids.size !== models.length) throw new Error("image model catalog contains duplicate model ids");
	const defaultModel = optionalText(source.defaultModel, "image model catalog.defaultModel", 200);
	if (defaultModel !== void 0 && !ids.has(defaultModel)) throw new Error(`image model catalog.defaultModel ${JSON.stringify(defaultModel)} is not in models`);
	return Object.freeze({
		schemaVersion: 1,
		revision: text(source.revision, "image model catalog.revision", 120),
		...defaultModel === void 0 ? {} : { defaultModel },
		models: Object.freeze(models)
	});
}
/** Decode one RFC 6901 JSON Pointer against a parsed JSON value. */
function jsonPointer(value, path) {
	if (path === "") return value;
	if (!path.startsWith("/")) throw new Error(`invalid JSON Pointer ${JSON.stringify(path)}`);
	let current = value;
	for (const raw of path.slice(1).split("/")) {
		const key = raw.replaceAll("~1", "/").replaceAll("~0", "~");
		if (Array.isArray(current)) {
			if (!/^(?:0|[1-9]\d*)$/u.test(key)) return void 0;
			current = current[Number(key)];
		} else if (current !== null && typeof current === "object") current = current[key];
		else return;
	}
	return current;
}
/** Human-readable capability summary for the model-discovery tool. */
function describeImageModel(model) {
	const capabilities = model.capabilities;
	const parts = [
		`${model.id} (${model.name})`,
		`${model.protocol}, up to ${String(capabilities.maxImages)} image${capabilities.maxImages === 1 ? "" : "s"}`,
		capabilities.imageEditing ? "supports reference images/editing" : "text-to-image only"
	];
	if (capabilities.referenceImages !== void 0) parts.push(`refs ≤ ${String(capabilities.referenceImages.max)} via ${capabilities.referenceImages.accepts.join("/")}`);
	if (capabilities.sizes !== void 0) parts.push(`sizes: ${capabilities.sizes.join(", ")}`);
	if (capabilities.aspectRatios !== void 0) parts.push(`aspect ratios: ${capabilities.aspectRatios.join(", ")}`);
	if (capabilities.resolutions !== void 0) parts.push(`resolutions: ${capabilities.resolutions.join(", ")}`);
	if (capabilities.qualities !== void 0) parts.push(`qualities: ${capabilities.qualities.join(", ")}`);
	if (capabilities.outputFormats !== void 0) parts.push(`formats: ${capabilities.outputFormats.join(", ")}`);
	if (model.notes !== void 0) parts.push(model.notes);
	return parts.join("; ");
}
//#endregion
//#region src/image-generation-config.ts
/** Credential reference the shared account provisioner writes. */
const DEFAULT_IMAGE_GENERATION_API_KEY_REF = HUACE_MAAS_API_KEY_REF;
/**
* Entry Config schema. The always-composed host settings row and the
* per-Session tool row share it; every field is volatile so a Plugins-page
* write reaches the next tool call without restarting the Host.
*/
const Config = z.object({
	enabled: z.boolean().default(false).volatile(),
	manifestUrl: z.string().default(DEFAULT_IMAGE_MODEL_MANIFEST_URL).volatile(),
	manifestCacheTtlMs: z.number().step(1).min(0).default(6e4).volatile(),
	apiKeyEnv: z.string().role("credential-ref").default(DEFAULT_IMAGE_GENERATION_API_KEY_REF).volatile(),
	requestTimeoutMs: z.number().step(1).min(1e3).default(3e5).volatile(),
	pollIntervalMs: z.number().step(1).min(100).default(2e3).volatile(),
	pollTimeoutMs: z.number().step(1).min(1e3).default(9e5).volatile(),
	defaultModel: z.string().default("").volatile(),
	modelConfigJson: z.string().default("").volatile()
});
/** Resolve the agent-row fallback used by focused service tests and old profiles. */
function resolveImageGenerationConfig(config) {
	return {
		enabled: config.enabled.get(),
		manifestUrl: config.manifestUrl.get(),
		manifestCacheTtlMs: config.manifestCacheTtlMs.get(),
		apiKeyEnv: config.apiKeyEnv.get(),
		requestTimeoutMs: config.requestTimeoutMs.get(),
		pollIntervalMs: config.pollIntervalMs.get(),
		pollTimeoutMs: config.pollTimeoutMs.get(),
		defaultModel: config.defaultModel.get(),
		modelConfigJson: config.modelConfigJson.get()
	};
}
function plainRecord(value) {
	return value !== null && typeof value === "object" && !Array.isArray(value) ? value : void 0;
}
function settingsValue(ctx) {
	const settings = ctx.get?.("settings");
	if (typeof settings?.describe !== "function") return void 0;
	return plainRecord(settings.describe().find((row) => String(row.ns) === DESKTOP_IMAGE_GENERATION_SETTINGS_NAMESPACE)?.value);
}
/**
* Read the always-composed settings row on every call, falling back to the
* per-Session row only when the Host has not composed the settings carrier.
*/
function resolveLiveImageGenerationConfig(ctx, fallback) {
	const value = settingsValue(ctx);
	const base = resolveImageGenerationConfig(fallback);
	const persisted = readImageGenerationPreferencesSync();
	if (value === void 0) return {
		...base,
		...persisted?.defaultModel === void 0 || base.defaultModel.trim().length > 0 ? {} : { defaultModel: persisted.defaultModel }
	};
	const string = (key, fallbackValue) => {
		const candidate = value[key];
		return typeof candidate === "string" ? candidate : fallbackValue;
	};
	const number = (key, fallbackValue) => {
		const candidate = value[key];
		return typeof candidate === "number" && Number.isFinite(candidate) ? candidate : fallbackValue;
	};
	const configuredDefault = string("defaultModel", base.defaultModel);
	return {
		enabled: typeof value.enabled === "boolean" ? value.enabled : base.enabled,
		manifestUrl: string("manifestUrl", base.manifestUrl),
		manifestCacheTtlMs: number("manifestCacheTtlMs", base.manifestCacheTtlMs),
		apiKeyEnv: string("apiKeyEnv", base.apiKeyEnv),
		requestTimeoutMs: number("requestTimeoutMs", base.requestTimeoutMs),
		pollIntervalMs: number("pollIntervalMs", base.pollIntervalMs),
		pollTimeoutMs: number("pollTimeoutMs", base.pollTimeoutMs),
		defaultModel: configuredDefault.trim().length > 0 || persisted?.defaultModel === void 0 ? configuredDefault : persisted.defaultModel,
		modelConfigJson: string("modelConfigJson", base.modelConfigJson)
	};
}
//#endregion
export { describeImageModel as a, readImageGenerationPreferences as c, DESKTOP_IMAGE_GENERATION_PLUGIN_ID as d, DESKTOP_IMAGE_GENERATION_SETTINGS_NAMESPACE as f, IMAGE_GENERATION_HISTORY_PATH as h, IMAGE_MODEL_MANIFEST_MAX_BYTES as i, writeImageGenerationPreferences as l, IMAGE_GENERATION_HISTORY_ASSET_PATH as m, resolveLiveImageGenerationConfig as n, jsonPointer as o, HUACE_MAAS_IMAGE_MODELS_PATH as p, DEFAULT_IMAGE_MODEL_MANIFEST_URL as r, parseImageModelCatalog as s, Config as t, DESKTOP_IMAGE_GENERATION_PACKAGE as u };

//# sourceMappingURL=image-generation-config-BjAA3yzv.js.map