import { i as IMAGE_MODEL_MANIFEST_MAX_BYTES, s as parseImageModelCatalog } from "./image-generation-config-BjAA3yzv.js";
import { n as readWindWorkAreas } from "./wind-work-areas-3d5QUK_g.js";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { mkdir, readFile, rename, stat as stat$1, writeFile } from "node:fs/promises";
import { DatabaseSync } from "node:sqlite";
import { SessionId } from "@deepseek-ai/dsh-session";
//#region src/image-catalog-source.ts
/**
* Remote image-model catalog loading with a bundled fallback.
*
* Catalog reads are unauthenticated and bounded. A coarse cache-busting query
* keeps the fixed OSS key refreshable despite its long edge-cache lifetime.
*/
const USER_AGENT = "wind-buddy-desktop";
/** Read the validated catalog bundled into the Desktop package. */
function readBundledImageModelCatalog() {
	const raw = readFileSync(new URL("../assets/image-models.json", import.meta.url), "utf8");
	return parseImageModelCatalog(JSON.parse(raw));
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
var ImageCatalogSource = class {
	injectedFetch;
	now;
	lastGood;
	lastGoodUrl;
	loadedAt = Number.NEGATIVE_INFINITY;
	bundled;
	/**
	* @param injectedFetch - fetch seam for tests and the Host.
	* @param now - clock seam.
	* @param bundled - validated bundled fallback.
	*/
	constructor(injectedFetch = fetch, now = Date.now, bundled = readBundledImageModelCatalog()) {
		this.injectedFetch = injectedFetch;
		this.now = now;
		this.bundled = bundled;
	}
	/** Return the validated catalog bundled with this build. */
	bundledCatalog() {
		return this.bundled;
	}
	/**
	* Read the current catalog. Remote failure never disables generation when a
	* last-known-good or bundled catalog can serve the selected model.
	*/
	async load(manifestUrl, options) {
		let url;
		try {
			url = new URL(manifestUrl);
		} catch (cause) {
			return this.fallback("the image model manifest URL is invalid", cause);
		}
		if (url.protocol !== "https:" || url.username !== "" || url.password !== "") return this.fallback("the image model manifest URL must be a credential-free https URL");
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
		let response;
		try {
			response = await this.injectedFetch(requestUrl, {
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
		} catch (cause) {
			return this.fallback(signal.aborted ? "the image model manifest request timed out" : `the image model manifest request failed: ${String(cause)}`, cause);
		}
		if (!response.ok) return this.fallback(`the image model manifest answered HTTP ${String(response.status)}`);
		let parsed;
		try {
			parsed = JSON.parse(await readLimitedText(response, IMAGE_MODEL_MANIFEST_MAX_BYTES, "image model manifest"));
			this.lastGood = parseImageModelCatalog(parsed);
			this.loadedAt = this.now();
			return {
				catalog: this.lastGood,
				source: "remote"
			};
		} catch (cause) {
			return this.fallback(`the image model manifest was rejected: ${cause instanceof Error ? cause.message : String(cause)}`, cause);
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
			warning: cause === void 0 ? warning : `${warning}; using bundled image models`
		};
	}
};
//#endregion
//#region src/image-model-resolver.ts
/**
* Merge the fixed image-model catalog with the current MaaS account listing
* and the profile's local overrides. `model_type: "image"` determines account
* membership except for the product default: that default must stay callable
* even when an account listing temporarily omits it. A known catalog entry
* remains authoritative for the actual `/queue/*` invocation. Unknown ids stay
* hidden until an explicit queue definition is supplied locally.
*/
/** Product-level default image model. It is independent of account listing order and catalog revision drift. */
const PRODUCT_DEFAULT_IMAGE_MODEL = "pai-image";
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
* Extract `model_type: image` entries from a MaaS model listing. The endpoint
* may arrive directly or as `{ data: [...] }`.
* @param value - raw listing value.
* @returns deduplicated synced image models in listing order.
*/
function syncedImageModelsFromListing(value) {
	const raw = Array.isArray(value) ? value : record$1(value)?.data;
	if (!Array.isArray(raw)) return [];
	const output = [];
	const seen = /* @__PURE__ */ new Set();
	for (const entry of raw) {
		const source = record$1(entry);
		const id = modelId(entry);
		if (id === void 0 || seen.has(id)) continue;
		if (text(source?.model_type, source?.modelType, source?.type) !== "image") continue;
		seen.add(id);
		const pricing = record$1(source?.pricing);
		const vendorId = source?.vendor_id ?? source?.vendorId;
		const next = {
			id,
			modelType: "image",
			supportedEndpointTypes: stringList(source?.supported_endpoint_types ?? source?.supportedEndpointTypes),
			capabilities: capabilityTags(source?.capabilities),
			...text(source?.name, source?.display_name, source?.displayName) === void 0 ? {} : { name: text(source?.name, source?.display_name, source?.displayName) },
			...text(source?.vendor, source?.vendor_name, source?.vendorName) === void 0 ? {} : { vendor: text(source?.vendor, source?.vendor_name, source?.vendorName) },
			...typeof vendorId === "number" && Number.isSafeInteger(vendorId) ? { vendorId } : {},
			...text(pricing?.summary) === void 0 ? {} : { pricingSummary: text(pricing?.summary) },
			...text(pricing?.currency) === void 0 ? {} : { currency: text(pricing?.currency) },
			...text(pricing?.billing_mode, pricing?.billingMode) === void 0 ? {} : { billingMode: text(pricing?.billing_mode, pricing?.billingMode) }
		};
		output.push(Object.freeze(next));
	}
	return Object.freeze(output);
}
/**
* Parse one local custom catalog. The accepted document is the same model
* definition shape as the remote catalog, with `schemaVersion`/`revision`
* optional; `models` may be an array or an object keyed by model id.
*/
function parseCustomImageModelCatalog(value) {
	const trimmed = value.trim();
	if (trimmed.length === 0 || trimmed === "{}" || trimmed === "[]") return void 0;
	let parsed;
	try {
		parsed = JSON.parse(trimmed);
	} catch (cause) {
		throw new Error("image-generation modelConfigJson is not valid JSON", { cause });
	}
	const source = record$1(parsed);
	if (source === void 0) throw new Error("image-generation modelConfigJson must be a JSON object");
	let models = source.models;
	if (record$1(models) !== void 0) models = Object.entries(models).map(([id, definition]) => ({
		...record$1(definition),
		id
	}));
	if (!Array.isArray(models)) throw new Error("image-generation modelConfigJson.models must be an array or object");
	return parseImageModelCatalog({
		schemaVersion: 1,
		revision: text(source.revision) ?? "custom",
		...text(source.defaultModel) === void 0 ? {} : { defaultModel: text(source.defaultModel) },
		models
	});
}
/**
* Resolve the effective model list. When the MaaS listing is available, only
* its image models (plus explicit local additions) are shown; when unavailable,
* the remote/bundled catalog remains the fallback.
*/
function resolveImageModelCatalog(base, synced, custom) {
	const baseById = new Map(base.models.map((model) => [model.id, model]));
	const customById = new Map(custom?.models.map((model) => [model.id, model]) ?? []);
	const chosen = /* @__PURE__ */ new Map();
	const add = (model, configSource, sync) => {
		if (chosen.has(model.id)) return;
		chosen.set(model.id, Object.freeze({
			...model,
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
			if (customModel !== void 0) {
				add(customModel, "custom", sync);
				continue;
			}
			const catalogModel = baseById.get(sync.id);
			if (catalogModel !== void 0) {
				add(catalogModel, "catalog", sync);
				continue;
			}
		}
		for (const model of custom?.models ?? []) add(model, "custom", synced.find((entry) => entry.id === model.id));
		if (custom?.defaultModel === void 0 && !chosen.has("pai-image")) {
			const productDefault = customById.get("pai-image") ?? baseById.get("pai-image");
			if (productDefault !== void 0) {
				const sync = synced.find((entry) => entry.id === PRODUCT_DEFAULT_IMAGE_MODEL);
				add(productDefault, customById.has("pai-image") ? "custom" : "catalog", sync);
			}
		}
	}
	const models = Object.freeze([...chosen.values()]);
	const defaultModel = [
		custom?.defaultModel,
		PRODUCT_DEFAULT_IMAGE_MODEL,
		base.defaultModel,
		models[0]?.id
	].find((candidate) => candidate !== void 0 && chosen.has(candidate));
	return Object.freeze({
		schemaVersion: 1,
		revision: custom === void 0 ? base.revision : `${base.revision}+custom`,
		...defaultModel === void 0 ? {} : { defaultModel },
		models
	});
}
//#endregion
//#region src/image-generation-history-store.ts
/**
* Durable profile-scoped history of image-generation calls.
*
* The Session already keeps each tool result, but the history page needs one
* stable index across conversations. SQLite owns the queryable call index and
* a normalized image table containing the durable attachment reference, its
* absolute local object path, and the provider URL as a fallback. Image bytes
* remain in the attachment store.
*/
const HISTORY_DIRECTORY = ".image-generation";
const HISTORY_DATABASE = "history.sqlite";
const LEGACY_HISTORY_FILE = "history.jsonl";
const SESSION_SYNC_FILE = "session-sync.json";
const MAX_QUERY_LENGTH = 500;
const MAX_PAGE_SIZE = 200;
const CURRENT_SCHEMA_VERSION = 3;
const historyDatabases = /* @__PURE__ */ new Map();
const writeQueues = /* @__PURE__ */ new Map();
const syncQueues = /* @__PURE__ */ new Map();
const backgroundSyncs = /* @__PURE__ */ new Map();
/** Resolve the active profile's SQLite history file without crossing profiles. */
function imageGenerationHistoryPath(ctx) {
	return join(profileDirectory(ctx), HISTORY_DIRECTORY, HISTORY_DATABASE);
}
/** Resolve the pre-SQLite JSONL file kept only for one-time migration. */
function legacyImageGenerationHistoryPath(ctx) {
	return join(profileDirectory(ctx), HISTORY_DIRECTORY, LEGACY_HISTORY_FILE);
}
function profileDirectory(ctx) {
	const owner = ctx;
	const profileDir = typeof owner.profileContext?.dir === "string" ? owner.profileContext.dir : typeof owner.desktopProfiles?.current?.dir === "string" ? owner.desktopProfiles.current.dir : void 0;
	if (profileDir === void 0 || profileDir.length === 0) throw new Error("image-generation history requires an active Desktop profile directory");
	return profileDir;
}
function sessionSyncPath(ctx) {
	return join(dirname(imageGenerationHistoryPath(ctx)), SESSION_SYNC_FILE);
}
function createCurrentSchema(db) {
	db.exec(`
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
      images_json TEXT NOT NULL,
      error TEXT,
      search_text TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS history_created_idx ON history(created_at DESC, id DESC);
    CREATE INDEX IF NOT EXISTS history_model_created_idx ON history(model_id, created_at DESC, id DESC);
    CREATE INDEX IF NOT EXISTS history_status_created_idx ON history(status, created_at DESC, id DESC);
    CREATE INDEX IF NOT EXISTS history_call_idx ON history(call_id);
    CREATE INDEX IF NOT EXISTS history_workspace_created_idx ON history(workspace_path, created_at DESC, id DESC);
    CREATE INDEX IF NOT EXISTS history_project_created_idx ON history(project_id, created_at DESC, id DESC);
    CREATE TABLE IF NOT EXISTS history_images (
      history_id TEXT NOT NULL,
      image_index INTEGER NOT NULL,
      attachment_id TEXT NOT NULL,
      media_type TEXT NOT NULL,
      bytes INTEGER NOT NULL,
      width INTEGER NOT NULL,
      height INTEGER NOT NULL,
      name TEXT,
      local_path TEXT,
      source_url TEXT,
      PRIMARY KEY(history_id, image_index),
      FOREIGN KEY(history_id) REFERENCES history(id) ON DELETE CASCADE
    );
    CREATE INDEX IF NOT EXISTS history_images_attachment_idx ON history_images(attachment_id);
    CREATE TABLE IF NOT EXISTS meta (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
  `);
}
function migrateVersionOne(db) {
	db.exec("PRAGMA foreign_keys = OFF");
	try {
		transaction(db, () => {
			db.exec(`
        ALTER TABLE history_images RENAME TO history_images_v1;
        ALTER TABLE history RENAME TO history_v1;
        DROP INDEX IF EXISTS history_created_idx;
        DROP INDEX IF EXISTS history_model_created_idx;
        DROP INDEX IF EXISTS history_status_created_idx;
        DROP INDEX IF EXISTS history_call_idx;
        DROP INDEX IF EXISTS history_images_attachment_idx;
      `);
			createCurrentSchema(db);
			db.exec(`
        INSERT INTO history (
          id, session_id, call_id, status, created_at, prompt, model_id,
          details_json, images_json, error, search_text
        )
        SELECT
          id, session_id, call_id, status, created_at, prompt, model_id,
          details_json, images_json, error, search_text
        FROM history_v1;
        INSERT INTO history_images (
          history_id, image_index, attachment_id, media_type, bytes, width, height,
          name, local_path, source_url
        )
        SELECT
          history_id, image_index, attachment_id, media_type, bytes, width, height,
          name, local_path, source_url
        FROM history_images_v1;
        DROP TABLE history_images_v1;
        DROP TABLE history_v1;
        PRAGMA user_version = 3;
      `);
		});
	} finally {
		db.exec("PRAGMA foreign_keys = ON");
	}
}
function migrateVersionTwo(db) {
	transaction(db, () => {
		db.exec(`
      ALTER TABLE history ADD COLUMN workspace_path TEXT;
      ALTER TABLE history ADD COLUMN project_id TEXT;
      CREATE INDEX IF NOT EXISTS history_workspace_created_idx ON history(workspace_path, created_at DESC, id DESC);
      CREATE INDEX IF NOT EXISTS history_project_created_idx ON history(project_id, created_at DESC, id DESC);
      PRAGMA user_version = 3;
    `);
	});
}
function recoverInterruptedRunningEntries(db) {
	const message = "图片生成被中断：应用在任务完成前退出";
	db.prepare(`
    UPDATE history
    SET status = 'error', error = ?, search_text = search_text || ' ' || ?
    WHERE status = 'running'
  `).run(message, message.toLocaleLowerCase());
}
function configureDatabase(db) {
	db.exec(`
    PRAGMA journal_mode = WAL;
    PRAGMA synchronous = NORMAL;
    PRAGMA busy_timeout = 5000;
  `);
	const versionRow = db.prepare("PRAGMA user_version").get();
	const version = typeof versionRow?.user_version === "number" ? versionRow.user_version : 0;
	if (version === 0) {
		db.exec("PRAGMA foreign_keys = ON");
		createCurrentSchema(db);
		db.exec(`PRAGMA user_version = ${String(CURRENT_SCHEMA_VERSION)}`);
		recoverInterruptedRunningEntries(db);
		return;
	}
	if (version === 1) {
		migrateVersionOne(db);
		recoverInterruptedRunningEntries(db);
		return;
	}
	if (version === 2) {
		db.exec("PRAGMA foreign_keys = ON");
		migrateVersionTwo(db);
		recoverInterruptedRunningEntries(db);
		return;
	}
	db.exec("PRAGMA foreign_keys = ON");
	if (version > CURRENT_SCHEMA_VERSION) throw new Error(`image-generation history schema ${String(version)} is newer than this build`);
	createCurrentSchema(db);
	recoverInterruptedRunningEntries(db);
}
async function historyDatabase(ctx) {
	const path = imageGenerationHistoryPath(ctx);
	const cached = historyDatabases.get(path);
	if (cached !== void 0) return await cached;
	const opened = (async () => {
		await mkdir(dirname(path), {
			recursive: true,
			mode: 448
		});
		const db = new DatabaseSync(path);
		try {
			configureDatabase(db);
			await importLegacyHistory(ctx, db);
			backfillHistoryScopes(ctx, db);
			return db;
		} catch (cause) {
			db.close();
			throw cause;
		}
	})();
	historyDatabases.set(path, opened);
	try {
		return await opened;
	} catch (cause) {
		historyDatabases.delete(path);
		throw cause;
	}
}
function transaction(db, run) {
	db.exec("BEGIN IMMEDIATE");
	try {
		run();
		db.exec("COMMIT");
	} catch (cause) {
		db.exec("ROLLBACK");
		throw cause;
	}
}
function record(value) {
	return value !== null && typeof value === "object" && !Array.isArray(value) ? value : void 0;
}
function isImageAttachment(value) {
	const image = record(value);
	return image !== void 0 && typeof image.attachmentId === "string" && typeof image.mediaType === "string" && typeof image.bytes === "number" && typeof image.width === "number" && typeof image.height === "number";
}
function historyImages(value) {
	if (!Array.isArray(value)) return [];
	return value.filter(isImageAttachment).map((image) => {
		const source = record(image);
		return {
			...image,
			...typeof source?.localPath !== "string" || source.localPath.length === 0 ? {} : { localPath: source.localPath },
			...typeof source?.sourceUrl !== "string" || source.sourceUrl.length === 0 ? {} : { sourceUrl: source.sourceUrl }
		};
	});
}
function isEntry(value) {
	if (value === null || typeof value !== "object" || Array.isArray(value)) return false;
	const entry = value;
	return typeof entry.id === "string" && typeof entry.sessionId === "string" && typeof entry.callId === "string" && (entry.status === "running" || entry.status === "success" || entry.status === "error") && typeof entry.createdAt === "number" && typeof entry.prompt === "string" && Array.isArray(entry.images);
}
function parseHistoryEntries(text) {
	const entries = [];
	for (const line of text.split("\n")) {
		if (line.trim().length === 0) continue;
		try {
			const parsed = JSON.parse(line);
			if (!isEntry(parsed)) continue;
			entries.push({
				...parsed,
				images: historyImages(parsed.images)
			});
		} catch {}
	}
	return entries;
}
function safeSourceUrl(value) {
	try {
		const url = new URL(value);
		return url.protocol === "https:" && url.username === "" && url.password === "" ? url.href : void 0;
	} catch {
		return;
	}
}
function sourceUrlsFromResponse(value) {
	const urls = [];
	const visit = (candidate) => {
		if (Array.isArray(candidate)) {
			for (const item of candidate) visit(item);
			return;
		}
		const source = record(candidate);
		if (source === void 0) return;
		for (const [key, entry] of Object.entries(source)) if (typeof entry === "string" && /^(?:url|image_url|imageUrl)$/u.test(key)) {
			const url = safeSourceUrl(entry);
			if (url !== void 0) urls.push(url);
		} else visit(entry);
	};
	visit(value);
	return [...new Set(urls)];
}
function sameWorkspacePath(left, right) {
	return left.replace(/[\\/]+$/u, "") === right.replace(/[\\/]+$/u, "");
}
/** Resolve the project/workspace of one generating Session. */
function resolveImageGenerationHistoryScope(ctx, sessionId) {
	const sessions = ctx.get("sessions");
	const registry = ctx.get("workspaceRegistry");
	const cwd = sessions?.get(SessionId(sessionId))?.header.cwd;
	const workspace = registry?.list().find((row) => row.sessionIds.includes(sessionId));
	const workspacePath = typeof cwd === "string" && cwd.length > 0 ? cwd : workspace?.path;
	const area = readWindWorkAreas().find((candidate) => candidate.archivedAt === null && (candidate.sessionId === sessionId || candidate.workspaceId !== null && candidate.workspaceId === workspace?.workspaceId || workspacePath !== void 0 && sameWorkspacePath(candidate.path, workspacePath)));
	return {
		...workspacePath === void 0 ? {} : { workspacePath },
		...area === void 0 ? {} : { projectId: area.id }
	};
}
function attachmentLocalPath(ctx, image) {
	const attachments = ctx.get("attachments");
	if (attachments === void 0) return void 0;
	try {
		return attachments.imageHostPath(image);
	} catch {
		return;
	}
}
function normalizeHistoryEntry(ctx, entry) {
	const sourceUrls = sourceUrlsFromResponse(entry.details?.response);
	const scope = resolveImageGenerationHistoryScope(ctx, entry.sessionId);
	const images = entry.images.map((image, index) => {
		const localPath = image.localPath ?? attachmentLocalPath(ctx, image);
		const sourceUrl = image.sourceUrl ?? sourceUrls[index];
		return {
			...image,
			...localPath === void 0 ? {} : { localPath },
			...sourceUrl === void 0 ? {} : { sourceUrl }
		};
	});
	return {
		...entry,
		...entry.workspacePath !== void 0 ? { workspacePath: entry.workspacePath } : scope.workspacePath === void 0 ? {} : { workspacePath: scope.workspacePath },
		...entry.projectId !== void 0 ? { projectId: entry.projectId } : scope.projectId === void 0 ? {} : { projectId: scope.projectId },
		images
	};
}
function searchText(entry) {
	return JSON.stringify({
		prompt: entry.prompt,
		modelId: entry.modelId,
		details: entry.details,
		error: entry.error
	}).toLocaleLowerCase();
}
function insertEntry(db, original) {
	const entry = { ...original };
	db.prepare(`
    INSERT INTO history (
      id, session_id, call_id, status, created_at, prompt, model_id,
      workspace_path, project_id, details_json, images_json, error, search_text
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(id) DO UPDATE SET
      session_id = excluded.session_id,
      call_id = excluded.call_id,
      status = excluded.status,
      created_at = excluded.created_at,
      prompt = excluded.prompt,
      model_id = excluded.model_id,
      workspace_path = excluded.workspace_path,
      project_id = excluded.project_id,
      details_json = excluded.details_json,
      images_json = excluded.images_json,
      error = excluded.error,
      search_text = excluded.search_text
  `).run(entry.id, entry.sessionId, entry.callId, entry.status, entry.createdAt, entry.prompt, entry.modelId ?? null, entry.workspacePath ?? null, entry.projectId ?? null, entry.details === void 0 ? null : JSON.stringify(entry.details), JSON.stringify(entry.images), entry.error ?? null, searchText(entry));
	db.prepare("DELETE FROM history_images WHERE history_id = ?").run(entry.id);
	const imageInsert = db.prepare(`
    INSERT INTO history_images (
      history_id, image_index, attachment_id, media_type, bytes, width, height,
      name, local_path, source_url
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
  `);
	for (const [index, image] of entry.images.entries()) imageInsert.run(entry.id, index, image.attachmentId, image.mediaType, image.bytes, image.width, image.height, image.name ?? null, image.localPath ?? null, image.sourceUrl ?? null);
}
async function importLegacyHistory(ctx, db) {
	const path = legacyImageGenerationHistoryPath(ctx);
	let info;
	try {
		info = await stat$1(path);
	} catch (cause) {
		if (cause.code === "ENOENT") return;
		throw cause;
	}
	const marker = `${String(info.mtimeMs)}:${String(info.size)}`;
	if (db.prepare("SELECT value FROM meta WHERE key = ?").get("legacy_jsonl_import")?.value === marker) return;
	const entries = parseHistoryEntries(await readFile(path, "utf8"));
	transaction(db, () => {
		for (const entry of entries) insertEntry(db, normalizeHistoryEntry(ctx, entry));
		db.prepare("INSERT INTO meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value").run("legacy_jsonl_import", marker);
	});
}
function backfillHistoryScopes(ctx, db) {
	const updates = db.prepare(`
    SELECT DISTINCT session_id FROM history
    WHERE session_id <> '' AND (workspace_path IS NULL OR project_id IS NULL)
  `).all().flatMap((row) => {
		if (typeof row.session_id !== "string") return [];
		const scope = resolveImageGenerationHistoryScope(ctx, row.session_id);
		if (scope.workspacePath === void 0 && scope.projectId === void 0) return [];
		return [{
			sessionId: row.session_id,
			scope
		}];
	});
	if (updates.length === 0) return;
	transaction(db, () => {
		const update = db.prepare(`
      UPDATE history
      SET workspace_path = COALESCE(workspace_path, ?), project_id = COALESCE(project_id, ?)
      WHERE session_id = ?
    `);
		for (const entry of updates) update.run(entry.scope.workspacePath ?? null, entry.scope.projectId ?? null, entry.sessionId);
	});
}
/** Append one record, serializing SQLite writes per history file. */
async function appendImageGenerationHistory(ctx, entry) {
	const db = await historyDatabase(ctx);
	const path = imageGenerationHistoryPath(ctx);
	const next = (writeQueues.get(path) ?? Promise.resolve()).catch(() => {}).then(() => {
		transaction(db, () => {
			insertEntry(db, normalizeHistoryEntry(ctx, entry));
		});
	});
	writeQueues.set(path, next);
	try {
		await next;
	} finally {
		if (writeQueues.get(path) === next) writeQueues.delete(path);
	}
}
function rowEntry(row) {
	const status = row.status;
	if (status !== "running" && status !== "success" && status !== "error" || typeof row.id !== "string" || typeof row.session_id !== "string" || typeof row.call_id !== "string" || typeof row.created_at !== "number" || typeof row.prompt !== "string") return void 0;
	let details;
	if (typeof row.details_json === "string") try {
		details = JSON.parse(row.details_json);
	} catch {
		details = void 0;
	}
	let images = [];
	if (typeof row.images_json === "string") try {
		images = historyImages(JSON.parse(row.images_json));
	} catch {
		images = [];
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
		images,
		...typeof row.error === "string" ? { error: row.error } : {}
	};
}
function textFromContent(content) {
	if (!Array.isArray(content)) return "";
	return content.map((part) => record(part)).filter((part) => part?.type === "text" && typeof part.text === "string").map((part) => part.text).join("\n");
}
function imagesFromContent(content) {
	if (!Array.isArray(content)) return [];
	const images = [];
	for (const value of content) {
		const block = record(value);
		if (block?.type !== "image" || !isImageAttachment(block.attachment)) continue;
		images.push(block.attachment);
	}
	return images;
}
function detailsFromMeta(meta) {
	const nested = record(record(meta)?.imageGeneration);
	const model = record(nested?.model);
	if (nested === void 0 || typeof nested.prompt !== "string" || typeof nested.protocol !== "string" || typeof nested.path !== "string" || model === void 0 || typeof model.id !== "string") return void 0;
	return nested;
}
function parsedArguments(value) {
	if (typeof value !== "string") return {};
	try {
		return record(JSON.parse(value)) ?? {};
	} catch {
		return {};
	}
}
/** Project settled image_generate result events into the profile index. */
function imageGenerationHistoryFromEvents(sessionId, events) {
	const calls = /* @__PURE__ */ new Map();
	for (const value of events) {
		const event = record(value);
		const data = record(event?.data);
		if (event?.type !== "tool/call" || typeof data?.callId !== "string" || typeof data.name !== "string") continue;
		calls.set(data.callId, {
			name: data.name,
			arguments: typeof data.arguments === "string" ? data.arguments : ""
		});
	}
	const output = [];
	for (const value of events) {
		const event = record(value);
		if (event?.type !== "tool/result") continue;
		const data = record(event.data);
		const message = record(data?.message);
		const callId = typeof message?.toolCallId === "string" ? message.toolCallId : void 0;
		if (callId === void 0 || calls.get(callId)?.name !== "image_generate") continue;
		const details = detailsFromMeta(data?.meta);
		const args = parsedArguments(calls.get(callId)?.arguments);
		const error = record(data?.error);
		const errorText = message?.isError === true ? typeof error?.reason === "string" ? error.reason : textFromContent(message.content).slice(0, 500) : void 0;
		const createdAt = typeof event.time === "number" ? event.time : details?.createdAt ?? 0;
		output.push({
			id: `session:${sessionId}:${callId}`,
			sessionId,
			callId,
			status: message?.isError === true ? "error" : "success",
			createdAt,
			prompt: details?.prompt ?? (typeof args.prompt === "string" ? args.prompt : ""),
			...details?.model.id === void 0 && typeof args.model !== "string" ? {} : { modelId: details?.model.id ?? String(args.model) },
			...details === void 0 ? {} : { details },
			images: imagesFromContent(message?.content),
			...errorText === void 0 ? {} : { error: errorText }
		});
	}
	return output;
}
async function readSessionSyncState(ctx) {
	try {
		const parsed = JSON.parse(await readFile(sessionSyncPath(ctx), "utf8"));
		if (parsed.version === 1 && record(parsed.sessions) !== void 0) {
			const sessions = {};
			for (const [id, revision] of Object.entries(parsed.sessions)) if (typeof revision === "string") sessions[id] = revision;
			return {
				version: 1,
				sessions
			};
		}
	} catch (cause) {
		if (cause.code !== "ENOENT" && !(cause instanceof SyntaxError)) throw cause;
	}
	return {
		version: 1,
		sessions: {}
	};
}
async function writeSessionSyncState(ctx, state) {
	const path = sessionSyncPath(ctx);
	await mkdir(dirname(path), {
		recursive: true,
		mode: 448
	});
	const temporary = `${path}.${process.pid}.tmp`;
	await writeFile(temporary, `${JSON.stringify(state)}\n`, {
		encoding: "utf8",
		mode: 384
	});
	await rename(temporary, path);
}
function sessionPersistenceOf(ctx) {
	const service = ctx.get?.call(ctx, "sessionPersistence");
	if (service === null || typeof service !== "object") return void 0;
	const candidate = service;
	return typeof candidate.list === "function" && typeof candidate.open === "function" ? candidate : void 0;
}
/**
* Backfill image calls that predate the profile index by replaying each changed
* persisted Session. Session call IDs deduplicate fork-inherited history.
*/
async function syncImageGenerationHistoryFromSessions(ctx) {
	const persistence = sessionPersistenceOf(ctx);
	if (persistence === void 0) return;
	const db = await historyDatabase(ctx);
	const lockPath = imageGenerationHistoryPath(ctx);
	const running = syncQueues.get(lockPath);
	if (running !== void 0) return await running;
	const run = (async () => {
		const state = await readSessionSyncState(ctx);
		const snapshots = await persistence.list();
		const sessions = { ...state.sessions };
		const knownCalls = new Set(db.prepare("SELECT call_id FROM history WHERE call_id <> ''").all().map((row) => row.call_id).filter((callId) => typeof callId === "string" && callId.length > 0));
		const appended = [];
		for (const snapshot of snapshots) {
			const sessionId = snapshot.header.id;
			if (sessions[sessionId] === snapshot.revision) continue;
			let handle;
			try {
				handle = await persistence.open(sessionId, "read");
				const result = await handle.read();
				for (const entry of imageGenerationHistoryFromEvents(sessionId, result.events)) {
					if (knownCalls.has(entry.callId)) continue;
					knownCalls.add(entry.callId);
					appended.push(normalizeHistoryEntry(ctx, entry));
				}
				sessions[sessionId] = snapshot.revision;
			} catch {} finally {
				if (handle !== void 0) await handle.close().catch(() => {});
			}
		}
		if (appended.length > 0) transaction(db, () => {
			for (const entry of appended) insertEntry(db, entry);
		});
		await writeSessionSyncState(ctx, {
			version: 1,
			sessions
		});
	})();
	syncQueues.set(lockPath, run);
	try {
		await run;
	} finally {
		if (syncQueues.get(lockPath) === run) syncQueues.delete(lockPath);
	}
}
/** Start the potentially slow legacy Session backfill without blocking history reads. */
function startImageGenerationHistorySync(ctx) {
	const path = imageGenerationHistoryPath(ctx);
	if (backgroundSyncs.has(path)) return;
	const run = syncImageGenerationHistoryFromSessions(ctx).catch(() => {});
	backgroundSyncs.set(path, run);
}
/** Resolve only one image row for the authenticated asset route. */
async function readImageGenerationHistoryImage(ctx, id, index) {
	const row = (await historyDatabase(ctx)).prepare(`
    SELECT attachment_id, media_type, bytes, width, height, name, local_path, source_url
    FROM history_images WHERE history_id = ? AND image_index = ?
  `).get(id, index);
	if (row === void 0 || typeof row.attachment_id !== "string" || typeof row.media_type !== "string" || typeof row.bytes !== "number" || typeof row.width !== "number" || typeof row.height !== "number") return void 0;
	return {
		historyId: id,
		index,
		attachmentId: row.attachment_id,
		mediaType: row.media_type,
		bytes: row.bytes,
		width: row.width,
		height: row.height,
		...typeof row.name === "string" ? { name: row.name } : {},
		...typeof row.local_path === "string" ? { localPath: row.local_path } : {},
		...typeof row.source_url === "string" ? { sourceUrl: row.source_url } : {}
	};
}
function escapedLike(value) {
	return value.replace(/[\\%_]/gu, (match) => `\\${match}`);
}
/** Search and page the profile history newest-first directly in SQLite. */
async function readImageGenerationHistory(ctx, query = {}) {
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
export { parseCustomImageModelCatalog as a, ImageCatalogSource as c, startImageGenerationHistorySync as i, readBundledImageModelCatalog as l, readImageGenerationHistory as n, resolveImageModelCatalog as o, readImageGenerationHistoryImage as r, syncedImageModelsFromListing as s, appendImageGenerationHistory as t };

//# sourceMappingURL=image-generation-history-store-EucksSgq.js.map