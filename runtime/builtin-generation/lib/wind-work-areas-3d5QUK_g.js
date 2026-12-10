import { mkdirSync, readFileSync, renameSync, unlinkSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { resolveDshHome } from "@deepseek-ai/dsh-home-paths";
import { randomUUID } from "node:crypto";
//#region src/wind-work-areas.ts
/**
* Scenario work areas.
*
* Every plugin-declared scenario (编剧创作, 日常办公, …) can own work areas: a
* directory the user picked plus the conversation bound to it. The record is
* durable so the sidebar can list a category's work areas across restarts, and
* it is deliberately scenario-agnostic — the category id is whatever the owning
* plugin declared in its skill frontmatter.
*/
const STORE_VERSION = 1;
const FILE_MODE = 384;
const DIRECTORY_MODE = 448;
/**
* Resolve the store file for one Harness home.
*
* @param home - Harness home directory; defaults to `$DSH_HOME` or `~/.dsh`.
* @returns absolute path of the JSON store.
*/
function windWorkAreaFile(home = resolveDshHome()) {
	return join(home, "desktop", "wind-work-areas.json");
}
function asString(value) {
	return typeof value === "string" && value.length > 0 ? value : void 0;
}
function parseArea(value) {
	if (typeof value !== "object" || value === null) return void 0;
	const row = value;
	const id = asString(row.id);
	const categoryId = asString(row.categoryId);
	const title = asString(row.title);
	const path = asString(row.path);
	const createdAt = asString(row.createdAt);
	if (id === void 0 || categoryId === void 0 || title === void 0 || path === void 0 || createdAt === void 0) return void 0;
	return {
		id,
		categoryId,
		title,
		path,
		sessionId: asString(row.sessionId) ?? null,
		workspaceId: asString(row.workspaceId) ?? null,
		createdAt,
		archivedAt: asString(row.archivedAt) ?? null
	};
}
/**
* Read every work area, tolerating a missing or corrupt store.
*
* @param file - store path.
* @returns the recorded work areas in file order.
*/
function readWindWorkAreas(file = windWorkAreaFile()) {
	let raw;
	try {
		raw = readFileSync(file, "utf8");
	} catch {
		return [];
	}
	try {
		const parsed = JSON.parse(raw);
		if (typeof parsed !== "object" || parsed === null) return [];
		const areas = parsed.areas;
		if (!Array.isArray(areas)) return [];
		return areas.map(parseArea).filter((area) => area !== void 0);
	} catch {
		return [];
	}
}
function writeWindWorkAreas(file, areas) {
	const document = {
		version: STORE_VERSION,
		areas
	};
	mkdirSync(dirname(file), {
		recursive: true,
		mode: DIRECTORY_MODE
	});
	const temporary = `${file}.${process.pid}.${randomUUID()}.tmp`;
	try {
		writeFileSync(temporary, `${JSON.stringify(document, null, 2)}\n`, {
			encoding: "utf8",
			flag: "wx",
			mode: FILE_MODE
		});
		renameSync(temporary, file);
	} finally {
		try {
			unlinkSync(temporary);
		} catch {}
	}
}
/** Derive a display title from a directory path. */
function workAreaTitleFromPath(path) {
	const trimmed = path.replace(/[\\/]+$/u, "");
	const base = trimmed.split(/[\\/]/u).pop();
	return base !== void 0 && base.length > 0 ? base : trimmed;
}
/**
* Create one work area under a scenario category.
*
* @param input - category, directory and optional title.
* @param file - store path.
* @returns the created record.
*/
function createWindWorkArea(input, file = windWorkAreaFile()) {
	const areas = readWindWorkAreas(file);
	const existing = areas.find((area) => area.categoryId === input.categoryId && area.path.replace(/[\\/]+$/u, "") === input.path.replace(/[\\/]+$/u, ""));
	if (existing !== void 0) return existing;
	const area = {
		id: randomUUID(),
		categoryId: input.categoryId,
		title: input.title !== void 0 && input.title.trim() !== "" ? input.title.trim() : workAreaTitleFromPath(input.path),
		path: input.path,
		sessionId: null,
		workspaceId: null,
		createdAt: (/* @__PURE__ */ new Date()).toISOString(),
		archivedAt: null
	};
	writeWindWorkAreas(file, [...areas, area]);
	return area;
}
/**
* Patch one work area (title, bound conversation, archived flag).
*
* @param id - work-area id.
* @param patch - fields to replace.
* @param file - store path.
* @returns the updated record, or undefined when the id is unknown.
*/
function updateWindWorkArea(id, patch, file = windWorkAreaFile()) {
	const areas = readWindWorkAreas(file);
	const index = areas.findIndex((area) => area.id === id);
	const current = areas[index];
	if (index === -1 || current === void 0) return void 0;
	const next = {
		...current,
		...patch.title === void 0 ? {} : { title: patch.title },
		...patch.sessionId === void 0 ? {} : { sessionId: patch.sessionId },
		...patch.workspaceId === void 0 ? {} : { workspaceId: patch.workspaceId },
		...patch.archivedAt === void 0 ? {} : { archivedAt: patch.archivedAt }
	};
	const updated = [...areas];
	updated[index] = next;
	writeWindWorkAreas(file, updated);
	return next;
}
//#endregion
export { windWorkAreaFile as i, readWindWorkAreas as n, updateWindWorkArea as r, createWindWorkArea as t };

//# sourceMappingURL=wind-work-areas-3d5QUK_g.js.map