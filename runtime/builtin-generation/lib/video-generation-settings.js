import { f as DESKTOP_VIDEO_GENERATION_SETTINGS_NAMESPACE, t as Config } from "./video-generation-config-BUhrFCcd.js";
//#region src/video-generation-settings.ts
/** Stable settings namespace and profile entry id. */
const name = DESKTOP_VIDEO_GENERATION_SETTINGS_NAMESPACE;
/** Build the live-config patch that restores personal preferences after profile loss. */
/** The full personal preference is authoritative after a profile recreation. */
function videoGenerationPreferencePatch(_current, preferences, user) {
	if (preferences === void 0) return {};
	const explicit = user !== null && typeof user === "object" && !Array.isArray(user) ? user : {};
	return {
		...preferences.enabled === void 0 || Object.hasOwn(explicit, "enabled") ? {} : { enabled: preferences.enabled },
		...preferences.defaultModel === void 0 || Object.hasOwn(explicit, "defaultModel") ? {} : { defaultModel: preferences.defaultModel }
	};
}
function preferencesFromSettings(value, user, previous) {
	if (value === void 0 && (user === null || typeof user !== "object" || Array.isArray(user))) return void 0;
	const explicit = user !== null && typeof user === "object" && !Array.isArray(user) ? user : {};
	const enabled = typeof explicit.enabled === "boolean" ? explicit.enabled : previous?.enabled ?? value?.enabled;
	const explicitDefaultModel = typeof explicit.defaultModel === "string" ? explicit.defaultModel.trim() : void 0;
	const resolvedDefaultModel = typeof value?.defaultModel === "string" ? value.defaultModel.trim() : void 0;
	const defaultModel = explicitDefaultModel === "" && resolvedDefaultModel !== void 0 && resolvedDefaultModel !== "" ? resolvedDefaultModel : explicitDefaultModel ?? resolvedDefaultModel ?? previous?.defaultModel;
	return {
		version: 1,
		...enabled === void 0 ? {} : { enabled },
		...defaultModel === void 0 ? {} : { defaultModel }
	};
}
/** Ignore an event whose requested revision is not the one the settings read returned. */
function videoGenerationPreferencesAtRevision(value, actualRevision, expectedRevision, user, previous) {
	if (expectedRevision !== void 0 && actualRevision !== expectedRevision) return void 0;
	return preferencesFromSettings(value, user, previous);
}
/** Keep the settings row as the live Profile projection; the shell owns mirroring. */
function apply(_ctx) {}
//#endregion
export { Config, apply, name, videoGenerationPreferencePatch, videoGenerationPreferencesAtRevision };

//# sourceMappingURL=video-generation-settings.js.map