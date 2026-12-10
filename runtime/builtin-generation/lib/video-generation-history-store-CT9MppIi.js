import { i as VIDEO_MODEL_MANIFEST_MAX_BYTES, s as parseVideoModelCatalog } from "./video-generation-config-BUhrFCcd.js";
import { n as readWindWorkAreas } from "./wind-work-areas-3d5QUK_g.js";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { mkdir } from "node:fs/promises";
import { DatabaseSync } from "node:sqlite";
//#region src/video-catalog-source.ts
/** Remote video-model catalog loading with a bundled fallback. */
const USER_AGENT = "wind-buddy-desktop";
/** Read the validated catalog bundled into the Desktop package. */
function readBundledVideoModelCatalog() {
	const raw = readFileSync(new URL("../assets/video-models.json", import.meta.url), "utf8");
	return parseVideoModelCatalog(JSON.parse(raw));
}
async function readLimitedText(response, maximum, label) {
	const declared = Number(response.headers.get("content-length"));
	if (Number.isFinite(declared) && declared > maximum) throw new Error(`${label} exceeds the ${String(maximum)}-byte limit`);
	if (response.body === null) return "";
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
	return new TextDecoder().decode(result);
}
/** Load and cache the remote catalog with a bundled fallback. */
var VideoCatalogSource = class {
	injectedFetch;
	now;
	lastGood;
	lastGoodUrl;
	loadedAt = Number.NEGATIVE_INFINITY;
	bundled;
	constructor(injectedFetch = fetch, now = Date.now, bundled = readBundledVideoModelCatalog()) {
		this.injectedFetch = injectedFetch;
		this.now = now;
		this.bundled = bundled;
	}
	/** Return the validated bundled catalog used by account-sync resolution. */
	bundledCatalog() {
		return this.bundled;
	}
	async load(manifestUrl, options) {
		let url;
		try {
			url = new URL(manifestUrl);
		} catch (cause) {
			return this.fallback("the video model manifest URL is invalid", cause);
		}
		if (url.protocol !== "https:" || url.username !== "" || url.password !== "") return this.fallback("the video model manifest URL must be a credential-free https URL");
		if (url.href !== this.lastGoodUrl) {
			this.lastGood = void 0;
			this.lastGoodUrl = url.href;
			this.loadedAt = Number.NEGATIVE_INFINITY;
		}
		if (options.force !== true && this.lastGood !== void 0 && this.now() - this.loadedAt < options.cacheTtlMs) return {
			catalog: this.lastGood,
			source: "remote"
		};
		const signal = AbortSignal.timeout(options.timeoutMs);
		const requestUrl = new URL(url);
		const bucketSeconds = Math.max(60, Math.ceil(options.cacheTtlMs / 1e3));
		requestUrl.searchParams.set("_wb", String(Math.floor(this.now() / (bucketSeconds * 1e3))));
		try {
			const response = await this.injectedFetch(requestUrl, {
				method: "GET",
				redirect: "error",
				cache: "no-store",
				headers: {
					accept: "application/json",
					"cache-control": "no-cache",
					"user-agent": USER_AGENT
				},
				signal
			});
			if (!response.ok) return this.fallback(`the video model manifest answered HTTP ${String(response.status)}`);
			const parsed = JSON.parse(await readLimitedText(response, VIDEO_MODEL_MANIFEST_MAX_BYTES, "video model manifest"));
			this.lastGood = parseVideoModelCatalog(parsed);
			this.loadedAt = this.now();
			return {
				catalog: this.lastGood,
				source: "remote"
			};
		} catch (cause) {
			return this.fallback(signal.aborted ? "the video model manifest request timed out" : `the video model manifest was rejected: ${cause instanceof Error ? cause.message : String(cause)}`, cause);
		}
	}
	fallback(warning, cause) {
		if (this.lastGood !== void 0) return {
			catalog: this.lastGood,
			source: "last-known-good",
			warning
		};
		return {
			catalog: this.bundled,
			source: "bundled",
			warning: cause === void 0 ? warning : `${warning}; using bundled video models`
		};
	}
};
//#endregion
//#region src/video-model-resolver.ts
/**
* Merge the fixed video-model catalog with the current MaaS account listing
* and the profile's local overrides. `model_type: "video"` is authoritative
* for account membership; a known catalog entry supplies the queue route.
*/
function record$1(value) {
	return value !== null && typeof value === "object" && !Array.isArray(value) ? value : void 0;
}
function text(...values) {
	for (const value of values) if (typeof value === "string" && value.trim().length > 0) return value.trim();
}
function modelId(value) {
	if (typeof value === "string") return text(value);
	const source = record$1(value);
	return source === void 0 ? void 0 : text(source.id, source.model, source.modelId, source.model_id);
}
function stringList(value) {
	if (!Array.isArray(value)) return Object.freeze([]);
	const output = [];
	for (const entry of value) {
		if (typeof entry !== "string") continue;
		const normalized = entry.trim();
		if (normalized.length === 0 || output.includes(normalized)) continue;
		output.push(normalized);
	}
	return Object.freeze(output);
}
function capabilityTags(value) {
	if (Array.isArray(value)) return stringList(value);
	const source = record$1(value);
	if (source === void 0) return Object.freeze([]);
	return Object.freeze(Object.entries(source).filter(([, enabled]) => enabled === true).map(([name]) => name));
}
/**
* Extract `model_type: video` entries from a MaaS model listing. The endpoint
* may arrive directly or as `{ data: [...] }`.
*/
function syncedVideoModelsFromListing(value) {
	const raw = Array.isArray(value) ? value : record$1(value)?.data;
	if (!Array.isArray(raw)) return [];
	const output = [];
	const seen = /* @__PURE__ */ new Set();
	for (const entry of raw) {
		const source = record$1(entry);
		const id = modelId(entry);
		if (id === void 0 || seen.has(id)) continue;
		if (text(source?.model_type, source?.modelType, source?.type) !== "video") continue;
		seen.add(id);
		const pricing = record$1(source?.pricing);
		const vendorId = source?.vendor_id ?? source?.vendorId;
		output.push(Object.freeze({
			id,
			name: text(source?.name, source?.display_name, source?.displayName) ?? id,
			modelType: "video",
			supportedEndpointTypes: stringList(source?.supported_endpoint_types ?? source?.supportedEndpointTypes),
			capabilities: capabilityTags(source?.capabilities),
			...text(source?.vendor, source?.vendor_name, source?.vendorName) === void 0 ? {} : { vendor: text(source?.vendor, source?.vendor_name, source?.vendorName) },
			...typeof vendorId === "number" && Number.isSafeInteger(vendorId) ? { vendorId } : {},
			...text(pricing?.summary) === void 0 ? {} : { pricingSummary: text(pricing?.summary) },
			...text(pricing?.currency) === void 0 ? {} : { currency: text(pricing?.currency) },
			...text(pricing?.billing_mode, pricing?.billingMode) === void 0 ? {} : { billingMode: text(pricing?.billing_mode, pricing?.billingMode) }
		}));
	}
	return output;
}
function modelMap(catalog) {
	const map = /* @__PURE__ */ new Map();
	for (const model of catalog?.models ?? []) {
		map.set(model.id, model);
		for (const alias of model.aliases ?? []) map.set(alias, model);
	}
	return map;
}
/** Parse local catalog overrides from the plugin's `modelConfigJson`. */
function parseCustomVideoModelCatalog(value) {
	const trimmed = value.trim();
	if (trimmed.length === 0 || trimmed === "{}" || trimmed === "[]") return void 0;
	let parsed;
	try {
		parsed = JSON.parse(trimmed);
	} catch (cause) {
		throw new Error("video-generation modelConfigJson is not valid JSON", { cause });
	}
	const source = record$1(parsed);
	if (source === void 0) throw new Error("video-generation modelConfigJson must be a JSON object");
	let models = source.models;
	if (record$1(models) !== void 0) models = Object.entries(models).map(([id, definition]) => ({
		...record$1(definition),
		id
	}));
	if (!Array.isArray(models)) throw new Error("video-generation modelConfigJson.models must be an array or object");
	return parseVideoModelCatalog({
		schemaVersion: 1,
		revision: text(source.revision) ?? "custom",
		...text(source.defaultModel) === void 0 ? {} : { defaultModel: text(source.defaultModel) },
		models
	});
}
/**
* Resolve the effective model list. When the MaaS listing is available, only
* its video models (plus explicit local additions) are shown; when unavailable,
* the remote/bundled catalog remains the fallback.
*/
function resolveVideoModelCatalog(base, synced, custom) {
	const baseById = modelMap(base);
	const customById = modelMap(custom);
	const chosen = /* @__PURE__ */ new Map();
	const add = (model, configSource, sync, publicId) => {
		const id = publicId ?? model.id;
		if (chosen.has(id)) return;
		chosen.set(id, Object.freeze({
			...model,
			id,
			...sync === void 0 || sync.name === void 0 || publicId === void 0 ? {} : { name: sync.name },
			configSource,
			...sync === void 0 ? {} : { sync }
		}));
	};
	if (synced === void 0) {
		for (const model of base.models) add(customById.get(model.id) ?? model, customById.has(model.id) ? "custom" : "catalog");
		for (const model of custom?.models ?? []) add(model, "custom");
	} else {
		for (const sync of synced) {
			const customModel = customById.get(sync.id);
			const baseModel = baseById.get(sync.id);
			if (customModel === void 0 && baseModel === void 0) continue;
			add(customModel ?? baseModel, customModel !== void 0 ? "custom" : "catalog", sync, sync.id);
		}
		for (const model of custom?.models ?? []) add(model, "custom", synced.find((entry) => entry.id === model.id), model.id);
	}
	const models = Object.freeze([...chosen.values()]);
	const defaultModel = [
		custom?.defaultModel,
		base.defaultModel,
		models[0]?.id
	].find((candidate) => candidate !== void 0 && chosen.has(candidate));
	return Object.freeze({
		schemaVersion: 1,
		revision: synced === void 0 ? custom === void 0 ? base.revision : `${base.revision}+custom` : `mas:${synced.map((model) => model.id).join(",")}${custom === void 0 ? "" : "+custom"}`,
		...defaultModel === void 0 ? {} : { defaultModel },
		models
	});
}
/** Keep the configured default first without implying list-order precedence to the model. */
function orderVideoModelsByDefault(models, defaultModel) {
	if (defaultModel === void 0) return models;
	const index = models.findIndex((model) => model.id === defaultModel);
	if (index <= 0) return models;
	return [
		models[index],
		...models.slice(0, index),
		...models.slice(index + 1)
	];
}
//#endregion
//#region src/video-generation-history-store.ts
/**
* Durable profile-scoped history of video-generation calls.
*
* SQLite owns the queryable call index and a normalized video table carrying
* the durable file reference, attachment path, provider URL, and MIME type.
*/
const HISTORY_DIRECTORY = ".video-generation";
const HISTORY_DATABASE = "history.sqlite";
const MAX_QUERY_LENGTH = 500;
const MAX_PAGE_SIZE = 200;
const CURRENT_SCHEMA_VERSION = 1;
const historyDatabases = /* @__PURE__ */ new Map();
const writeQueues = /* @__PURE__ */ new Map();
/** Resolve the active profile's SQLite history file without crossing profiles. */
function videoGenerationHistoryPath(ctx) {
	return join(profileDirectory(ctx), HISTORY_DIRECTORY, HISTORY_DATABASE);
}
function profileDirectory(ctx) {
	const owner = ctx;
	const profileDir = typeof owner.profileContext?.dir === "string" ? owner.profileContext.dir : typeof owner.desktopProfiles?.current?.dir === "string" ? owner.desktopProfiles.current.dir : void 0;
	if (profileDir === void 0 || profileDir.length === 0) throw new Error("video-generation history requires an active Desktop profile directory");
	return profileDir;
}
function createSchema(db) {
	db.exec(`
    CREATE TABLE IF NOT EXISTS meta (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS history (
      id TEXT PRIMARY KEY,
      session_id TEXT NOT NULL,
      call_id TEXT NOT NULL,
      status TEXT NOT NULL CHECK (status IN ('running', 'success', 'error')),
      created_at INTEGER NOT NULL,
      prompt TEXT NOT NULL,
      model_id TEXT,
      workspace_path TEXT,
      project_id TEXT,
      details_json TEXT,
      videos_json TEXT NOT NULL,
      error TEXT,
      search_text TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS history_created_idx ON history(created_at DESC, id DESC);
    CREATE INDEX IF NOT EXISTS history_model_created_idx ON history(model_id, created_at DESC, id DESC);
    CREATE INDEX IF NOT EXISTS history_status_created_idx ON history(status, created_at DESC, id DESC);
    CREATE INDEX IF NOT EXISTS history_workspace_created_idx ON history(workspace_path, created_at DESC, id DESC);
    CREATE INDEX IF NOT EXISTS history_project_created_idx ON history(project_id, created_at DESC, id DESC);
    CREATE INDEX IF NOT EXISTS history_session_created_idx ON history(session_id, created_at DESC, id DESC);
    CREATE TABLE IF NOT EXISTS history_videos (
      history_id TEXT NOT NULL,
      video_index INTEGER NOT NULL,
      attachment_id TEXT NOT NULL,
      media_type TEXT NOT NULL,
      bytes INTEGER NOT NULL,
      name TEXT NOT NULL,
      local_path TEXT,
      source_url TEXT,
      duration_seconds REAL,
      width INTEGER,
      height INTEGER,
      PRIMARY KEY (history_id, video_index),
      FOREIGN KEY (history_id) REFERENCES history(id) ON DELETE CASCADE
    );
    CREATE INDEX IF NOT EXISTS history_videos_history_idx ON history_videos(history_id, video_index);
  `);
	if (db.prepare("PRAGMA user_version").get()?.user_version !== CURRENT_SCHEMA_VERSION) db.exec(`PRAGMA user_version = ${String(CURRENT_SCHEMA_VERSION)}`);
	db.prepare(`
    UPDATE history
    SET status = 'error', error = COALESCE(error, '应用在视频任务完成前退出，任务状态未知')
    WHERE status = 'running' AND created_at < ?
  `).run(Date.now() - 1e4);
}
async function historyDatabase(ctx) {
	const path = videoGenerationHistoryPath(ctx);
	const cached = historyDatabases.get(path);
	if (cached !== void 0) return cached;
	const opened = (async () => {
		await mkdir(dirname(path), {
			recursive: true,
			mode: 448
		});
		const db = new DatabaseSync(path);
		db.exec("PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA busy_timeout = 5000;");
		createSchema(db);
		return db;
	})();
	historyDatabases.set(path, opened);
	try {
		return await opened;
	} catch (cause) {
		historyDatabases.delete(path);
		throw cause;
	}
}
function transaction(db, work) {
	db.exec("BEGIN IMMEDIATE");
	try {
		work();
		db.exec("COMMIT");
	} catch (cause) {
		try {
			db.exec("ROLLBACK");
		} catch {}
		throw cause;
	}
}
function record(value) {
	return value !== null && typeof value === "object" && !Array.isArray(value) ? value : void 0;
}
function isFileAttachment(value) {
	const source = record(value);
	return source !== void 0 && typeof source.attachmentId === "string" && typeof source.name === "string" && typeof source.bytes === "number";
}
function isVideo(value) {
	if (!isFileAttachment(value)) return false;
	const source = record(value);
	return source !== void 0 && typeof source.mediaType === "string";
}
function historyVideos(value) {
	if (!Array.isArray(value)) return [];
	return value.filter(isVideo).map((video) => ({
		attachmentId: video.attachmentId,
		name: video.name,
		bytes: video.bytes,
		mediaType: video.mediaType,
		...video.localPath === void 0 ? {} : { localPath: video.localPath },
		...video.sourceUrl === void 0 ? {} : { sourceUrl: video.sourceUrl },
		...video.durationSeconds === void 0 ? {} : { durationSeconds: video.durationSeconds },
		...video.width === void 0 ? {} : { width: video.width },
		...video.height === void 0 ? {} : { height: video.height }
	}));
}
function sameWorkspacePath(left, right) {
	return left.replaceAll("\\", "/").replace(/\/+$/u, "") === right.replaceAll("\\", "/").replace(/\/+$/u, "");
}
/** Resolve project/workspace metadata for one generating Session. */
function resolveVideoGenerationHistoryScope(ctx, sessionId, preferredWorkspacePath) {
	const workspace = ctx.get("workspaceRegistry")?.list().find((row) => row.sessionIds.includes(sessionId));
	const workspacePath = preferredWorkspacePath ?? workspace?.path;
	const area = readWindWorkAreas().find((candidate) => candidate.archivedAt === null && (workspace?.workspaceId !== void 0 && candidate.workspaceId !== null && candidate.workspaceId === workspace.workspaceId || workspacePath !== void 0 && sameWorkspacePath(candidate.path, workspacePath)));
	return {
		...workspacePath === void 0 ? {} : { workspacePath },
		...area === void 0 ? {} : { projectId: area.id }
	};
}
function searchText(entry) {
	return [
		entry.prompt,
		entry.modelId ?? "",
		entry.error ?? "",
		entry.details === void 0 ? "" : JSON.stringify(entry.details)
	].join("\n").slice(0, 128 * 1024).toLocaleLowerCase();
}
function insertEntry(db, entry) {
	db.prepare(`
    INSERT INTO history (
      id, session_id, call_id, status, created_at, prompt, model_id,
      workspace_path, project_id, details_json, videos_json, error, search_text
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(id) DO UPDATE SET
      status = excluded.status,
      prompt = excluded.prompt,
      model_id = excluded.model_id,
      workspace_path = COALESCE(excluded.workspace_path, history.workspace_path),
      project_id = COALESCE(excluded.project_id, history.project_id),
      details_json = excluded.details_json,
      videos_json = excluded.videos_json,
      error = excluded.error,
      search_text = excluded.search_text
  `).run(entry.id, entry.sessionId, entry.callId, entry.status, entry.createdAt, entry.prompt, entry.modelId ?? null, entry.workspacePath ?? null, entry.projectId ?? null, entry.details === void 0 ? null : JSON.stringify(entry.details), JSON.stringify(entry.videos), entry.error ?? null, searchText(entry));
	db.prepare("DELETE FROM history_videos WHERE history_id = ?").run(entry.id);
	const videoInsert = db.prepare(`
    INSERT INTO history_videos (
      history_id, video_index, attachment_id, media_type, bytes, name,
      local_path, source_url, duration_seconds, width, height
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
  `);
	for (const [index, video] of entry.videos.entries()) videoInsert.run(entry.id, index, video.attachmentId, video.mediaType, video.bytes, video.name, video.localPath ?? null, video.sourceUrl ?? null, video.durationSeconds ?? null, video.width ?? null, video.height ?? null);
}
function rowEntry(row) {
	if (typeof row.id !== "string" || typeof row.session_id !== "string" || typeof row.call_id !== "string" || typeof row.created_at !== "number" || typeof row.prompt !== "string") return void 0;
	const status = row.status === "running" || row.status === "success" || row.status === "error" ? row.status : void 0;
	if (status === void 0) return void 0;
	let details;
	if (typeof row.details_json === "string") try {
		details = record(JSON.parse(row.details_json));
	} catch {
		details = void 0;
	}
	let videos = [];
	if (typeof row.videos_json === "string") try {
		videos = historyVideos(JSON.parse(row.videos_json));
	} catch {
		videos = [];
	}
	return {
		id: row.id,
		sessionId: row.session_id,
		callId: row.call_id,
		status,
		createdAt: row.created_at,
		prompt: row.prompt,
		...typeof row.model_id === "string" ? { modelId: row.model_id } : {},
		...typeof row.workspace_path === "string" ? { workspacePath: row.workspace_path } : {},
		...typeof row.project_id === "string" ? { projectId: row.project_id } : {},
		...details === void 0 ? {} : { details },
		videos,
		...typeof row.error === "string" ? { error: row.error } : {}
	};
}
/** Upsert one running, success, or failed video-generation call. */
async function appendVideoGenerationHistory(ctx, entry) {
	const db = await historyDatabase(ctx);
	const path = videoGenerationHistoryPath(ctx);
	const normalized = Object.freeze({
		...entry,
		...resolveVideoGenerationHistoryScope(ctx, entry.sessionId, entry.workspacePath)
	});
	const run = (writeQueues.get(path) ?? Promise.resolve()).catch(() => {}).then(() => {
		transaction(db, () => {
			insertEntry(db, normalized);
		});
	});
	writeQueues.set(path, run);
	try {
		await run;
	} finally {
		if (writeQueues.get(path) === run) writeQueues.delete(path);
	}
}
/** Resolve only one video row for the authenticated asset route. */
async function readVideoGenerationHistoryVideo(ctx, id, index) {
	const row = (await historyDatabase(ctx)).prepare(`
    SELECT attachment_id, media_type, bytes, name, local_path, source_url,
           duration_seconds, width, height
    FROM history_videos WHERE history_id = ? AND video_index = ?
  `).get(id, index);
	if (row === void 0 || typeof row.attachment_id !== "string" || typeof row.media_type !== "string" || typeof row.bytes !== "number" || typeof row.name !== "string") return void 0;
	return {
		historyId: id,
		index,
		attachmentId: row.attachment_id,
		mediaType: row.media_type,
		bytes: row.bytes,
		name: row.name,
		...typeof row.local_path === "string" ? { localPath: row.local_path } : {},
		...typeof row.source_url === "string" ? { sourceUrl: row.source_url } : {},
		...typeof row.duration_seconds === "number" ? { durationSeconds: row.duration_seconds } : {},
		...typeof row.width === "number" ? { width: row.width } : {},
		...typeof row.height === "number" ? { height: row.height } : {}
	};
}
function escapedLike(value) {
	return value.replace(/[\\%_]/gu, (match) => `\\${match}`);
}
/** Search and page the profile history newest-first directly in SQLite. */
async function readVideoGenerationHistory(ctx, query = {}) {
	const db = await historyDatabase(ctx);
	const conditions = [];
	const parameters = [];
	if (query.model !== void 0) {
		conditions.push("model_id = ?");
		parameters.push(query.model);
	}
	if (query.status !== void 0) {
		conditions.push("status = ?");
		parameters.push(query.status);
	}
	if (query.workspacePath !== void 0) {
		conditions.push("workspace_path = ?");
		parameters.push(query.workspacePath);
	}
	if (query.projectId !== void 0) {
		conditions.push("project_id = ?");
		parameters.push(query.projectId);
	}
	if (query.sessionId !== void 0) {
		conditions.push("session_id = ?");
		parameters.push(query.sessionId);
	}
	if (query.from !== void 0) {
		conditions.push("created_at >= ?");
		parameters.push(query.from);
	}
	if (query.to !== void 0) {
		conditions.push("created_at <= ?");
		parameters.push(query.to);
	}
	const needle = query.q?.trim().toLocaleLowerCase().slice(0, MAX_QUERY_LENGTH);
	if (needle !== void 0 && needle.length > 0) {
		conditions.push("search_text LIKE ? ESCAPE '\\'");
		parameters.push(`%${escapedLike(needle)}%`);
	}
	const where = conditions.length === 0 ? "" : `WHERE ${conditions.join(" AND ")}`;
	const totalRow = db.prepare(`SELECT COUNT(*) AS total FROM history ${where}`).get(...parameters);
	const total = typeof totalRow?.total === "number" ? totalRow.total : 0;
	const models = db.prepare(`SELECT DISTINCT model_id FROM history ${where}${where === "" ? " WHERE" : " AND"} model_id IS NOT NULL ORDER BY model_id`).all(...parameters).map((row) => row.model_id).filter((model) => typeof model === "string");
	const limit = Math.max(1, Math.min(MAX_PAGE_SIZE, Math.trunc(query.limit ?? 60)));
	const offset = Math.max(0, Math.trunc(query.offset ?? 0));
	const items = db.prepare(`
    SELECT * FROM history ${where}
    ORDER BY created_at DESC, id DESC
    LIMIT ? OFFSET ?
  `).all(...parameters, limit, offset).map((row) => rowEntry(row)).filter((entry) => entry !== void 0);
	return Object.freeze({
		items: Object.freeze(items),
		total,
		models: Object.freeze(models)
	});
}
//#endregion
export { parseCustomVideoModelCatalog as a, VideoCatalogSource as c, orderVideoModelsByDefault as i, readBundledVideoModelCatalog as l, readVideoGenerationHistory as n, resolveVideoModelCatalog as o, readVideoGenerationHistoryVideo as r, syncedVideoModelsFromListing as s, appendVideoGenerationHistory as t };

//# sourceMappingURL=video-generation-history-store-CT9MppIi.js.map