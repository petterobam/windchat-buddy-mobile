//#region src/huace-maas-contract.ts
/** Stable identifiers shared by the Host bootstrap and Desktop client UI. */
/** 华策 MaaS deployment origin every managed route (models, search, usage) hangs off. */
const HUACE_MAAS_BASE_URL = "https://chat.huacemedia.com/api/mobile/model-proxy";
/** OpenAI-compatible model serving base the managed key is provisioned for. */
const HUACE_MODEL_API_BASE_URL = `${HUACE_MAAS_BASE_URL}/v1`;
/** Virtual MaaS model the deployment's web-search relay is billed and routed under. */
const HUACE_WEB_SEARCH_MODEL = "qiniu-web-search";
/** Absolute web-search relay endpoint the Desktop-owned provider calls. */
const HUACE_WEB_SEARCH_ENDPOINT = `${HUACE_MAAS_BASE_URL}/v1/search/web`;
/** Credential reference holding the managed account key the routes authenticate with. */
const HUACE_MAAS_API_KEY_REF = "HUACE_MAAS_API_KEY";
/** Credential reference holding the signed-in user token used by 有风 Chat uploads. */
const WIND_CHAT_ACCESS_TOKEN_REF = "WIND_CHAT_ACCESS_TOKEN";
const HUACE_MAAS_PROVIDER = "huace-default";
const HUACE_MAAS_DISPLAY_NAME = "华策默认模型";
/**
* Same-origin Desktop route exposing the managed account's model display
* metadata (供应商 + `pricing.summary`) to the renderer. The managed key never
* leaves the Host: the route reads it from the credential store itself.
*/
const HUACE_MAAS_MODELS_PATH = "/aigc-maas/models";
//#endregion
export { HUACE_MAAS_PROVIDER as a, HUACE_WEB_SEARCH_MODEL as c, HUACE_MAAS_MODELS_PATH as i, WIND_CHAT_ACCESS_TOKEN_REF as l, HUACE_MAAS_BASE_URL as n, HUACE_MODEL_API_BASE_URL as o, HUACE_MAAS_DISPLAY_NAME as r, HUACE_WEB_SEARCH_ENDPOINT as s, HUACE_MAAS_API_KEY_REF as t };

//# sourceMappingURL=huace-maas-contract-CPYgaPQA.js.map