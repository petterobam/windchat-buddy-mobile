import { t as HUACE_MAAS_API_KEY_REF } from "./huace-maas-contract-CPYgaPQA.js";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import z from "@deepseek-ai/schemastery";
import { resolveDshHome } from "@deepseek-ai/dsh-home-paths";
import { mkdir, readFile } from "node:fs/promises";
import { writeFileAtomic } from "@deepseek-ai/dsh-atomic-write";
//#region src/video-generation-contract.ts
/** Agent-preset entry id; also the settings namespace the Plugins card edits. */
const DESKTOP_VIDEO_GENERATION_PLUGIN_ID = "desktop-video-generation";
/** Always-composed host settings row; owns the feature switch outside any Session. */
const DESKTOP_VIDEO_GENERATION_SETTINGS_NAMESPACE = "desktop-video-generation-settings";
/** Package export named by the preset row. */
const DESKTOP_VIDEO_GENERATION_PACKAGE = "dsh-plugin-desktop/video-generation";
/** Same-origin route returning synced video models and their effective config. */
const HUACE_MAAS_VIDEO_MODELS_PATH = "/aigc-maas/video-models";
/** Same-origin route serving the profile-wide generated-video history. */
const VIDEO_GENERATION_HISTORY_PATH = "/aigc-maas/video-generation/history";
/** Same-origin route serving one attachment referenced by a history record. */
const VIDEO_GENERATION_HISTORY_ASSET_PATH = "/aigc-maas/video-generation/history-asset";
//#endregion
//#region src/video-generation-preferences.ts
/** Durable per-user video-generation preferences stored outside the disposable profile. */
const FILE_NAME = "video-generation.json";
const FILE_MODE = 384;
const DIRECTORY_MODE = 448;
const MAX_MODEL_ID_LENGTH = 512;
/** Resolve the fixed personal preference file under the active Harness home. */
function videoGenerationPreferencesPath(home = resolveDshHome()) {
	return join(home, FILE_NAME);
}
function normalize(value) {
	if (value === null || typeof value !== "object" || Array.isArray(value)) return void 0;
	const source = value;
	const enabled = typeof source.enabled === "boolean" ? source.enabled : void 0;
	const defaultModel = typeof source.defaultModel === "string" && source.defaultModel.length <= MAX_MODEL_ID_LENGTH ? source.defaultModel.trim() : void 0;
	const updatedAt = typeof source.updatedAt === "number" && Number.isSafeInteger(source.updatedAt) && source.updatedAt > 0 ? source.updatedAt : void 0;
	if (enabled === void 0 && defaultModel === void 0) return void 0;
	return {
		version: 1,
		...enabled === void 0 ? {} : { enabled },
		...defaultModel === void 0 ? {} : { defaultModel },
		...updatedAt === void 0 ? {} : { updatedAt }
	};
}
/** Read personal preferences; a missing or malformed file is treated as unset. */
async function readVideoGenerationPreferences(home = resolveDshHome()) {
	try {
		return normalize(JSON.parse(await readFile(videoGenerationPreferencesPath(home), "utf8")));
	} catch {
		return;
	}
}
/** Synchronous read used by the live tool-config resolver on the hot path. */
function readVideoGenerationPreferencesSync(home = resolveDshHome()) {
	try {
		return normalize(JSON.parse(readFileSync(videoGenerationPreferencesPath(home), "utf8")));
	} catch {
		return;
	}
}
/** Atomically persist personal preferences with owner-only permissions. */
async function writeVideoGenerationPreferences(preferences, home = resolveDshHome()) {
	const path = videoGenerationPreferencesPath(home);
	await mkdir(dirname(path), {
		recursive: true,
		mode: DIRECTORY_MODE
	});
	const normalized = normalize(preferences) ?? { version: 1 };
	await writeFileAtomic(path, `${JSON.stringify({
		...normalized,
		updatedAt: Date.now()
	}, null, 2)}\n`, { mode: FILE_MODE });
}
/** Fixed public location operators update without shipping a new Desktop build. */
const DEFAULT_VIDEO_MODEL_MANIFEST_URL = "https://aigc-oss.huacemedia.com/upload/wind-chat/video-models.json";
/** Hard ceiling for the remote catalog. */
const VIDEO_MODEL_MANIFEST_MAX_BYTES = 768 * 1024;
/** Supported async video protocols. The queue protocol is the default. */
const VIDEO_MODEL_PROTOCOLS = ["maas-queue"];
/** Canonical request fields a catalog may map onto provider JSON keys. */
const VIDEO_REQUEST_FIELDS = [
	"model",
	"prompt",
	"firstFrameImage",
	"lastFrameImage",
	"referenceImages",
	"referenceVideos",
	"referenceAudios",
	"duration",
	"resolution",
	"aspectRatio",
	"generateAudio",
	"mode"
];
/** Request-body value types a catalog can force for one mapped field. */
const VIDEO_REQUEST_VALUE_TYPES = [
	"string",
	"number",
	"integer"
];
const MAX_MODELS = 256;
const MODEL_ID = /^[A-Za-z0-9][A-Za-z0-9._:/+-]{0,199}$/u;
const SAFE_FIELD = /^[A-Za-z0-9_][A-Za-z0-9_.-]{0,99}$/u;
const MAX_OPTIONAL_LIST = 64;
const MAX_OPTIONAL_LIST_ITEM = 200;
function record(value, label) {
	if (value === null || typeof value !== "object" || Array.isArray(value)) throw new Error(`${label} must be an object`);
	return value;
}
function text(value, label, maximum = 500) {
	if (typeof value !== "string" || value.trim().length === 0 || value.length > maximum) throw new Error(`${label} must be a non-empty string of at most ${String(maximum)} characters`);
	return value.trim();
}
function optionalText(value, label, maximum = 500) {
	return value === void 0 ? void 0 : text(value, label, maximum);
}
function modelId(value, label) {
	const id = text(value, label, 200);
	if (!MODEL_ID.test(id)) throw new Error(`${label} is not a valid model id`);
	return id;
}
function optionalStringList(value, label) {
	if (value === void 0) return void 0;
	if (!Array.isArray(value) || value.length > MAX_OPTIONAL_LIST) throw new Error(`${label} must be an array with at most ${String(MAX_OPTIONAL_LIST)} entries`);
	const output = [];
	for (const [index, entry] of value.entries()) {
		const normalized = text(entry, `${label}[${String(index)}]`, MAX_OPTIONAL_LIST_ITEM);
		if (!output.includes(normalized)) output.push(normalized);
	}
	return Object.freeze(output);
}
function positiveInteger(value, label) {
	if (value === void 0) return void 0;
	if (typeof value !== "number" || !Number.isSafeInteger(value) || value < 1) throw new Error(`${label} must be a positive integer`);
	return value;
}
function boolean(value, label) {
	if (typeof value !== "boolean") throw new Error(`${label} must be a boolean`);
	return value;
}
function optionalBoolean(value, label) {
	return value === void 0 ? void 0 : boolean(value, label);
}
function pointer(value, label) {
	const found = text(value, label, 500);
	if (!found.startsWith("/")) throw new Error(`${label} must be a JSON Pointer`);
	return found;
}
function optionalPointer(value, label) {
	return value === void 0 ? void 0 : pointer(value, label);
}
function providerPath(value, label) {
	const found = text(value, label, 1e3);
	if (!found.startsWith("/") || found.startsWith("//") || found.includes("\\")) throw new Error(`${label} must be an absolute provider path`);
	return found;
}
function fixedJson(value, label, depth = 0) {
	if (depth > 12) throw new Error(`${label} exceeds the maximum JSON depth`);
	if (value === null || typeof value === "boolean") return value;
	if (typeof value === "number") {
		if (!Number.isFinite(value)) throw new Error(`${label} contains a non-finite number`);
		return value;
	}
	if (typeof value === "string") return value.length <= 16e3 ? value : value.slice(0, 16e3);
	if (Array.isArray(value)) return Object.freeze(value.slice(0, 64).map((entry, index) => fixedJson(entry, `${label}[${String(index)}]`, depth + 1)));
	const source = record(value, label);
	const output = Object.create(null);
	for (const [key, entry] of Object.entries(source).slice(0, 128)) {
		if (!SAFE_FIELD.test(key) || key === "__proto__" || key === "prototype" || key === "constructor") throw new Error(`${label} contains an unsafe field name`);
		output[key] = fixedJson(entry, `${label}.${key}`, depth + 1);
	}
	return Object.freeze(output);
}
function submitPaths(value, label) {
	const source = record(value, label);
	const output = {
		...source.textToVideo === void 0 ? {} : { textToVideo: providerPath(source.textToVideo, `${label}.textToVideo`) },
		...source.imageToVideo === void 0 ? {} : { imageToVideo: providerPath(source.imageToVideo, `${label}.imageToVideo`) },
		...source.startEndToVideo === void 0 ? {} : { startEndToVideo: providerPath(source.startEndToVideo, `${label}.startEndToVideo`) },
		...source.referenceToVideo === void 0 ? {} : { referenceToVideo: providerPath(source.referenceToVideo, `${label}.referenceToVideo`) }
	};
	return Object.freeze(output);
}
function requestSpec(value, label) {
	const source = record(value, label);
	const rawFields = source.fields === void 0 ? {} : record(source.fields, `${label}.fields`);
	const fields = {};
	for (const key of VIDEO_REQUEST_FIELDS) {
		const raw = rawFields[key];
		if (raw === void 0) continue;
		const field = text(raw, `${label}.fields.${key}`, 500);
		if (!field.startsWith("/") && !SAFE_FIELD.test(field)) throw new Error(`${label}.fields.${key} must be a field name or JSON Pointer`);
		fields[key] = field;
	}
	const rawFieldTypes = source.fieldTypes === void 0 ? {} : record(source.fieldTypes, `${label}.fieldTypes`);
	const fieldTypes = {};
	for (const key of VIDEO_REQUEST_FIELDS) {
		const raw = rawFieldTypes[key];
		if (raw === void 0) continue;
		const valueType = text(raw, `${label}.fieldTypes.${key}`, 100);
		if (!VIDEO_REQUEST_VALUE_TYPES.includes(valueType)) throw new Error(`${label}.fieldTypes.${key} must be one of ${VIDEO_REQUEST_VALUE_TYPES.join(", ")}`);
		if (fields[key] === void 0) throw new Error(`${label}.fieldTypes.${key} requires a mapped field`);
		fieldTypes[key] = valueType;
	}
	const rawFixed = source.fixed === void 0 ? {} : record(source.fixed, `${label}.fixed`);
	const fixed = Object.create(null);
	for (const [key, raw] of Object.entries(rawFixed)) {
		if (!SAFE_FIELD.test(key) || key === "__proto__" || key === "prototype" || key === "constructor") throw new Error(`${label}.fixed contains an unsafe field name`);
		fixed[key] = fixedJson(raw, `${label}.fixed.${key}`);
	}
	const options = optionalStringList(source.options, `${label}.options`);
	return Object.freeze({
		fields: Object.freeze(fields),
		...Object.keys(fieldTypes).length === 0 ? {} : { fieldTypes: Object.freeze(fieldTypes) },
		...Object.keys(fixed).length === 0 ? {} : { fixed: Object.freeze(fixed) },
		...options === void 0 ? {} : { options }
	});
}
function capabilities(value, label) {
	const source = record(value, label);
	const durationsRaw = source.durations === void 0 ? void 0 : record(source.durations, `${label}.durations`);
	let durations;
	if (durationsRaw !== void 0) {
		const min = positiveInteger(durationsRaw.min, `${label}.durations.min`);
		const max = positiveInteger(durationsRaw.max, `${label}.durations.max`);
		if (min === void 0 || max === void 0 || min > max) throw new Error(`${label}.durations needs positive min <= max`);
		const values = optionalStringList(durationsRaw.values, `${label}.durations.values`);
		durations = Object.freeze({
			min,
			max,
			...values === void 0 ? {} : { values }
		});
	}
	return Object.freeze({
		textToVideo: boolean(source.textToVideo, `${label}.textToVideo`),
		imageToVideo: boolean(source.imageToVideo, `${label}.imageToVideo`),
		...optionalBoolean(source.startEndToVideo, `${label}.startEndToVideo`) === void 0 ? {} : { startEndToVideo: optionalBoolean(source.startEndToVideo, `${label}.startEndToVideo`) },
		referenceToVideo: boolean(source.referenceToVideo, `${label}.referenceToVideo`),
		...positiveInteger(source.maxReferenceImages, `${label}.maxReferenceImages`) === void 0 ? {} : { maxReferenceImages: positiveInteger(source.maxReferenceImages, `${label}.maxReferenceImages`) },
		...positiveInteger(source.maxReferenceVideos, `${label}.maxReferenceVideos`) === void 0 ? {} : { maxReferenceVideos: positiveInteger(source.maxReferenceVideos, `${label}.maxReferenceVideos`) },
		...positiveInteger(source.maxReferenceAudios, `${label}.maxReferenceAudios`) === void 0 ? {} : { maxReferenceAudios: positiveInteger(source.maxReferenceAudios, `${label}.maxReferenceAudios`) },
		...optionalStringList(source.resolutions, `${label}.resolutions`) === void 0 ? {} : { resolutions: optionalStringList(source.resolutions, `${label}.resolutions`) },
		...optionalStringList(source.aspectRatios, `${label}.aspectRatios`) === void 0 ? {} : { aspectRatios: optionalStringList(source.aspectRatios, `${label}.aspectRatios`) },
		...durations === void 0 ? {} : { durations },
		...optionalStringList(source.modes, `${label}.modes`) === void 0 ? {} : { modes: optionalStringList(source.modes, `${label}.modes`) },
		...optionalBoolean(source.generateAudio, `${label}.generateAudio`) === void 0 ? {} : { generateAudio: optionalBoolean(source.generateAudio, `${label}.generateAudio`) },
		...positiveInteger(source.promptMaxChars, `${label}.promptMaxChars`) === void 0 ? {} : { promptMaxChars: positiveInteger(source.promptMaxChars, `${label}.promptMaxChars`) }
	});
}
function responseSpec(value, label) {
	const source = record(value, label);
	return Object.freeze({
		videosPath: pointer(source.videosPath, `${label}.videosPath`),
		...optionalStringList(source.urlFields, `${label}.urlFields`) === void 0 ? {} : { urlFields: optionalStringList(source.urlFields, `${label}.urlFields`).map((entry, index) => pointer(entry, `${label}.urlFields[${String(index)}]`)) },
		...optionalStringList(source.contentTypeFields, `${label}.contentTypeFields`) === void 0 ? {} : { contentTypeFields: optionalStringList(source.contentTypeFields, `${label}.contentTypeFields`).map((entry, index) => pointer(entry, `${label}.contentTypeFields[${String(index)}]`)) },
		...optionalStringList(source.durationFields, `${label}.durationFields`) === void 0 ? {} : { durationFields: optionalStringList(source.durationFields, `${label}.durationFields`).map((entry, index) => pointer(entry, `${label}.durationFields[${String(index)}]`)) },
		...optionalPointer(source.statusPath, `${label}.statusPath`) === void 0 ? {} : { statusPath: optionalPointer(source.statusPath, `${label}.statusPath`) },
		...optionalPointer(source.taskIdPath, `${label}.taskIdPath`) === void 0 ? {} : { taskIdPath: optionalPointer(source.taskIdPath, `${label}.taskIdPath`) },
		...optionalPointer(source.statusUrlPath, `${label}.statusUrlPath`) === void 0 ? {} : { statusUrlPath: optionalPointer(source.statusUrlPath, `${label}.statusUrlPath`) },
		...optionalPointer(source.responseUrlPath, `${label}.responseUrlPath`) === void 0 ? {} : { responseUrlPath: optionalPointer(source.responseUrlPath, `${label}.responseUrlPath`) },
		...optionalText(source.completedStatus, `${label}.completedStatus`, 100) === void 0 ? {} : { completedStatus: optionalText(source.completedStatus, `${label}.completedStatus`, 100) },
		...optionalText(source.failedStatus, `${label}.failedStatus`, 100) === void 0 ? {} : { failedStatus: optionalText(source.failedStatus, `${label}.failedStatus`, 100) },
		...optionalPointer(source.errorPath, `${label}.errorPath`) === void 0 ? {} : { errorPath: optionalPointer(source.errorPath, `${label}.errorPath`) }
	});
}
function model(value, index) {
	const label = `video model catalog.models[${String(index)}]`;
	const source = record(value, label);
	const id = modelId(source.id, `${label}.id`);
	const protocol = text(source.protocol, `${label}.protocol`, 100);
	if (!VIDEO_MODEL_PROTOCOLS.includes(protocol)) throw new Error(`${label}.protocol must be one of ${VIDEO_MODEL_PROTOCOLS.join(", ")}`);
	const aliases = optionalStringList(source.aliases, `${label}.aliases`)?.map((entry, aliasIndex) => modelId(entry, `${label}.aliases[${String(aliasIndex)}]`));
	const request = requestSpec(source.request, `${label}.request`);
	const caps = capabilities(source.capabilities, `${label}.capabilities`);
	const response = responseSpec(source.response, `${label}.response`);
	const paths = submitPaths(source.submitPaths, `${label}.submitPaths`);
	if (request.fields?.prompt === void 0) throw new Error(`${label} must map the prompt field`);
	if (Object.keys(paths).length === 0) throw new Error(`${label} must declare at least one queue submit path`);
	if (caps.textToVideo && paths.textToVideo === void 0) throw new Error(`${label} supports text-to-video without a path`);
	if (caps.imageToVideo && paths.imageToVideo === void 0) throw new Error(`${label} supports image-to-video without a path`);
	if (caps.startEndToVideo && paths.startEndToVideo === void 0) throw new Error(`${label} supports start-end-to-video without a path`);
	if (caps.referenceToVideo && paths.referenceToVideo === void 0) throw new Error(`${label} supports reference-to-video without a path`);
	if (caps.imageToVideo && request.fields?.firstFrameImage === void 0) throw new Error(`${label} supports image-to-video without a first-frame field`);
	if (caps.startEndToVideo && request.fields?.lastFrameImage === void 0) throw new Error(`${label} supports start-end-to-video without an end-frame field`);
	if (caps.referenceToVideo && request.fields?.referenceImages === void 0 && request.fields?.referenceVideos === void 0 && request.fields?.referenceAudios === void 0) throw new Error(`${label} supports reference-to-video without a reference field`);
	return Object.freeze({
		id,
		name: text(source.name, `${label}.name`, 200),
		...aliases === void 0 ? {} : { aliases: Object.freeze(aliases) },
		...optionalText(source.vendor, `${label}.vendor`, 200) === void 0 ? {} : { vendor: optionalText(source.vendor, `${label}.vendor`, 200) },
		protocol,
		submitPaths: paths,
		request,
		capabilities: caps,
		response,
		...optionalText(source.notes, `${label}.notes`, 2e3) === void 0 ? {} : { notes: optionalText(source.notes, `${label}.notes`, 2e3) }
	});
}
/**
* Validate one parsed remote, bundled, or local catalog.
* @param value - untrusted parsed JSON.
* @returns a deeply frozen catalog.
*/
function parseVideoModelCatalog(value) {
	const source = record(value, "video model catalog");
	if (source.schemaVersion !== 1) throw new Error(`video model catalog schemaVersion must be ${String(1)}`);
	if (!Array.isArray(source.models) || source.models.length > MAX_MODELS) throw new Error(`video model catalog.models must be an array with at most ${String(MAX_MODELS)} entries`);
	const models = source.models.map(model);
	const ids = /* @__PURE__ */ new Set();
	for (const entry of models) for (const id of [entry.id, ...entry.aliases ?? []]) {
		if (ids.has(id)) throw new Error(`video model catalog contains duplicate model id or alias ${id}`);
		ids.add(id);
	}
	const defaultModel = optionalText(source.defaultModel, "video model catalog.defaultModel", 200);
	if (defaultModel !== void 0 && !ids.has(defaultModel)) throw new Error(`video model catalog.defaultModel ${JSON.stringify(defaultModel)} is not in models or aliases`);
	return Object.freeze({
		schemaVersion: 1,
		revision: text(source.revision, "video model catalog.revision", 120),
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
/** Human-readable capability summary for model discovery and settings. */
function describeVideoModel(model) {
	const caps = model.capabilities;
	const parts = [
		`${model.id} (${model.name})`,
		model.protocol,
		[
			caps.textToVideo ? "text-to-video" : void 0,
			caps.imageToVideo ? "image-to-video" : void 0,
			caps.startEndToVideo ? "start-end" : void 0,
			caps.referenceToVideo ? "reference-to-video" : void 0
		].filter((entry) => entry !== void 0).join("/")
	];
	if (caps.durations !== void 0) parts.push(caps.durations.values?.length ? `durations: ${caps.durations.values.join(", ")}` : `duration: ${String(caps.durations.min)}-${String(caps.durations.max)}s`);
	if (caps.resolutions !== void 0) parts.push(`resolutions: ${caps.resolutions.join(", ")}`);
	if (caps.aspectRatios !== void 0) parts.push(`aspect ratios: ${caps.aspectRatios.join(", ")}`);
	if (caps.modes !== void 0) parts.push(`modes: ${caps.modes.join(", ")}`);
	if (caps.maxReferenceImages !== void 0) parts.push(`reference images ≤ ${String(caps.maxReferenceImages)}`);
	if (caps.maxReferenceVideos !== void 0) parts.push(`reference videos ≤ ${String(caps.maxReferenceVideos)}`);
	if (caps.maxReferenceAudios !== void 0) parts.push(`reference audio ≤ ${String(caps.maxReferenceAudios)}`);
	if (caps.generateAudio === true) parts.push("audio generation");
	if (model.notes !== void 0) parts.push(model.notes);
	return parts.join("; ");
}
//#endregion
//#region src/video-generation-config.ts
const DEFAULT_VIDEO_GENERATION_MANIFEST_CACHE_TTL_MS = 6e4;
const DEFAULT_VIDEO_GENERATION_REQUEST_TIMEOUT_MS = 6e4;
const DEFAULT_VIDEO_GENERATION_POLL_INTERVAL_MS = 5e3;
const DEFAULT_VIDEO_GENERATION_POLL_TIMEOUT_MS = 18e5;
const DEFAULT_VIDEO_GENERATION_API_KEY_REF = HUACE_MAAS_API_KEY_REF;
/** Entry Config schema shared by the always-composed settings row and the tool row. */
const Config = z.object({
	enabled: z.boolean().default(false).volatile(),
	manifestUrl: z.string().default(DEFAULT_VIDEO_MODEL_MANIFEST_URL).volatile(),
	manifestCacheTtlMs: z.number().step(1).min(0).default(DEFAULT_VIDEO_GENERATION_MANIFEST_CACHE_TTL_MS).volatile(),
	apiKeyEnv: z.string().role("credential-ref").default(DEFAULT_VIDEO_GENERATION_API_KEY_REF).volatile(),
	requestTimeoutMs: z.number().step(1).min(1e3).default(DEFAULT_VIDEO_GENERATION_REQUEST_TIMEOUT_MS).volatile(),
	pollIntervalMs: z.number().step(1).min(100).default(DEFAULT_VIDEO_GENERATION_POLL_INTERVAL_MS).volatile(),
	pollTimeoutMs: z.number().step(1).min(1e3).default(DEFAULT_VIDEO_GENERATION_POLL_TIMEOUT_MS).volatile(),
	defaultModel: z.string().default("").volatile(),
	modelConfigJson: z.string().default("").volatile()
});
/** Resolve the agent-row fallback used by focused service tests and old profiles. */
function resolveVideoGenerationConfig(config) {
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
	return plainRecord(settings.describe().find((row) => String(row.ns) === DESKTOP_VIDEO_GENERATION_SETTINGS_NAMESPACE)?.value);
}
/**
* Read the always-composed settings row on every call, falling back to the
* per-Session row only when the Host has not composed the settings carrier.
*/
function resolveLiveVideoGenerationConfig(ctx, fallback) {
	const value = settingsValue(ctx);
	const base = resolveVideoGenerationConfig(fallback);
	const persisted = readVideoGenerationPreferencesSync();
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
export { describeVideoModel as a, readVideoGenerationPreferences as c, DESKTOP_VIDEO_GENERATION_PLUGIN_ID as d, DESKTOP_VIDEO_GENERATION_SETTINGS_NAMESPACE as f, VIDEO_GENERATION_HISTORY_PATH as h, VIDEO_MODEL_MANIFEST_MAX_BYTES as i, writeVideoGenerationPreferences as l, VIDEO_GENERATION_HISTORY_ASSET_PATH as m, resolveLiveVideoGenerationConfig as n, jsonPointer as o, HUACE_MAAS_VIDEO_MODELS_PATH as p, DEFAULT_VIDEO_MODEL_MANIFEST_URL as r, parseVideoModelCatalog as s, Config as t, DESKTOP_VIDEO_GENERATION_PACKAGE as u };

//# sourceMappingURL=video-generation-config-BUhrFCcd.js.map