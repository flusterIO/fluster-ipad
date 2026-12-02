import { initializeConundrumWeb, attachConundrumWasm } from "@conundrum/ts";
import { replaceYoutubeEmbedsInApp } from "./youtube_embed_fallback";

declare global {
    interface WindowEventMap {
        "wasm-loaded": CustomEvent;
    }
}

export const initializeWebView = () => {
    initializeConundrumWeb();
    attachConundrumWasm();
    replaceYoutubeEmbedsInApp();
}
