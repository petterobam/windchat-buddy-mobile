const WIND_CHAT_API_BASE = process.env.WIND_CHAT_API_BASE || "https://chat.huacemedia.com";
import { l as WIND_CHAT_ACCESS_TOKEN_REF } from "./huace-maas-contract-CPYgaPQA.js";
import { basename, extname } from "node:path";
import { credentialRef } from "@deepseek-ai/dsh-credentials";
//#region src/generation-media-upload-service.ts
/** Host-side upload bridge from local generation media to 有风 Chat's public file store. */
/** Hard cap shared with 有风 Chat's default `/api/files` upload limit. */
const GENERATION_MEDIA_MAX_BYTES = 50 * 1024 * 1024;
/** Supported local media extensions and the MIME type sent to 有风 Chat. */
const GENERATION_MEDIA_MIME = Object.freeze({
	".gif": "image/gif",
	".jpeg": "image/jpeg",
	".jpg": "image/jpeg",
	".png": "image/png",
	".webp": "image/webp",
	".mp4": "video/mp4",
	".mov": "video/quicktime",
	".m4v": "video/x-m4v",
	".webm": "video/webm",
	".mp3": "audio/mpeg",
	".m4a": "audio/mp4",
	".aac": "audio/aac",
	".wav": "audio/wav",
	".ogg": "audio/ogg"
});
/** Detect supported media from bytes when an attachment has no usable extension. */
function sniffGenerationMedia(bytes) {
	if (bytes.length >= 3 && bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255) return {
		mimeType: "image/jpeg",
		extension: ".jpg"
	};
	if (bytes.length >= 8 && bytes.subarray(0, 8).every((value, index) => value === [
		137,
		80,
		78,
		71,
		13,
		10,
		26,
		10
	][index])) return {
		mimeType: "image/png",
		extension: ".png"
	};
	const prefix6 = bytes.length >= 6 ? Buffer.from(bytes.subarray(0, 6)).toString("ascii") : "";
	if (prefix6 === "GIF87a" || prefix6 === "GIF89a") return {
		mimeType: "image/gif",
		extension: ".gif"
	};
	if (bytes.length >= 12 && Buffer.from(bytes.subarray(0, 4)).toString("ascii") === "RIFF" && Buffer.from(bytes.subarray(8, 12)).toString("ascii") === "WEBP") return {
		mimeType: "image/webp",
		extension: ".webp"
	};
	if (bytes.length >= 12 && Buffer.from(bytes.subarray(0, 4)).toString("ascii") === "RIFF" && Buffer.from(bytes.subarray(8, 12)).toString("ascii") === "WAVE") return {
		mimeType: "audio/wav",
		extension: ".wav"
	};
	if (bytes.length >= 4 && Buffer.from(bytes.subarray(0, 4)).toString("ascii") === "OggS") return {
		mimeType: "audio/ogg",
		extension: ".ogg"
	};
	if (bytes.length >= 3 && Buffer.from(bytes.subarray(0, 3)).toString("ascii") === "ID3" || bytes.length >= 2 && bytes[0] === 255 && (bytes[1] & 224) === 224) return {
		mimeType: "audio/mpeg",
		extension: ".mp3"
	};
	if (bytes.length >= 12 && Buffer.from(bytes.subarray(4, 8)).toString("ascii") === "ftyp") return {
		mimeType: "video/mp4",
		extension: ".mp4"
	};
	if (bytes.length >= 4 && bytes[0] === 26 && bytes[1] === 69 && bytes[2] === 223 && bytes[3] === 163) return {
		mimeType: "video/webm",
		extension: ".webm"
	};
	return null;
}
/** Upload one in-memory media blob and return its public HTTPS URL. */
async function uploadGenerationMediaBytes(input) {
	if (input.accessToken.trim().length === 0) throw new Error("有风 Chat upload requires a signed-in access token");
	const form = new FormData();
	form.append("file", new Blob([new Uint8Array(input.bytes)], { type: input.mimeType }), input.filename);
	const fetcher = input.fetcher ?? fetch;
	const apiBase = (input.apiBase ?? WIND_CHAT_API_BASE).replace(/\/+$/u, "");
	let response;
	try {
		response = await fetcher(new URL("/api/files", apiBase), {
			method: "POST",
			redirect: "error",
			headers: {
				accept: "application/json",
				authorization: `Bearer ${input.accessToken}`
			},
			body: form,
			...input.signal === void 0 ? {} : { signal: input.signal }
		});
	} catch (cause) {
		throw new Error("有风 Chat media upload service is unavailable", { cause });
	}
	let body;
	try {
		body = await response.json();
	} catch {
		body = void 0;
	}
	if (!response.ok) {
		const detail = body !== null && typeof body === "object" && !Array.isArray(body) ? body.detail : void 0;
		const suffix = typeof detail === "string" && detail.trim().length > 0 ? `: ${detail.trim().slice(0, 300)}` : "";
		if (response.status === 401 || response.status === 403) throw new Error(`有风 Chat rejected the upload token${suffix}; sign in again`);
		throw new Error(`有风 Chat media upload failed with HTTP ${String(response.status)}${suffix}`);
	}
	const url = body !== null && typeof body === "object" && !Array.isArray(body) ? body.oss_url : void 0;
	if (typeof url !== "string" || !/^https:\/\//iu.test(url)) throw new Error("有风 Chat upload did not return a public HTTPS URL");
	return url;
}
/** Build the Host uploader backed by the protected Chat access token and DSH filesystem. */
function createGenerationMediaUploader(options) {
	const tokenRef = credentialRef(WIND_CHAT_ACCESS_TOKEN_REF);
	return { async uploadLocal(path, workspacePath, signal) {
		const trimmed = path.trim();
		if (trimmed.length === 0) throw new Error("local media path cannot be empty");
		if (/^(?:data:|https?:)/iu.test(trimmed)) throw new Error("local media upload requires a filesystem path, not a data or HTTP URI");
		const token = (await options.credentials.resolve(tokenRef))?.value;
		signal?.throwIfAborted();
		if (typeof token !== "string" || token.trim().length === 0) throw new Error("有风 Chat upload credential is missing; sign in again");
		const target = await options.fs.resolve(trimmed, {
			...workspacePath === void 0 ? {} : { cwd: workspacePath },
			...signal === void 0 ? {} : { signal }
		});
		const info = await options.fs.stat(target, signal);
		if (info === void 0 || info.type !== "file") throw new Error(`local media is not a regular file: ${JSON.stringify(trimmed)}`);
		if (info.size !== void 0 && info.size > 52428800) throw new Error(`local media exceeds the ${String(GENERATION_MEDIA_MAX_BYTES)}-byte upload limit`);
		const filename = basename(target.displayPath);
		const bytes = await options.fs.readBytes(target, signal, GENERATION_MEDIA_MAX_BYTES);
		const extensionMime = GENERATION_MEDIA_MIME[extname(filename).toLowerCase()];
		const sniffed = extensionMime === void 0 ? sniffGenerationMedia(bytes) : null;
		const mimeType = extensionMime ?? sniffed?.mimeType;
		if (mimeType === void 0) throw new Error(`local media type is not supported for upload: ${JSON.stringify(filename)}`);
		return await uploadGenerationMediaBytes({
			bytes,
			filename: sniffed === null ? filename : `${filename}${sniffed.extension}`,
			mimeType,
			accessToken: token,
			...options.fetcher === void 0 ? {} : { fetcher: options.fetcher },
			...options.apiBase === void 0 ? {} : { apiBase: options.apiBase },
			...signal === void 0 ? {} : { signal }
		});
	} };
}
//#endregion
export { createGenerationMediaUploader as t };

//# sourceMappingURL=generation-media-upload-service-83FfAgvt.js.map