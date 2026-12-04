import { VERSION } from "../version";
import { CONFIG } from "./config";

const host = location.hostname;
const path = location.pathname || "";
export const isFrame = window.self !== window.top;
export const isChatEmbed = /^\/embed\/[^/]+\/chat\/?$/.test(path);
export const isEmbed =
    host === "player.twitch.tv" ||
    host === "embed.twitch.tv" ||
    path.startsWith("/embed/");

const hiddenGetter = Object.getOwnPropertyDescriptor(
    Document.prototype,
    "hidden",
)?.get;

export const isDocumentHidden = (): boolean =>
    hiddenGetter
        ? !!hiddenGetter.call(document)
        : document.visibilityState === "hidden";

export const pageGlobal = (
    typeof unsafeWindow === "object" && unsafeWindow ? unsafeWindow : window
) as Window & typeof globalThis;

const RUNTIME_KEY = "__twitchStabilityKitRuntime";

export function claimRuntime(): boolean {
    try {
        if ((pageGlobal as unknown as Record<string, unknown>)[RUNTIME_KEY])
            return false;
        Object.defineProperty(pageGlobal, RUNTIME_KEY, {
            value: Object.freeze({ version: VERSION }),
            configurable: true,
        });
    } catch {
        if (document.documentElement?.dataset.twitchStabilityKit) return false;
    }
    return true;
}

export function markRuntime(): void {
    if (
        document.documentElement &&
        document.documentElement.dataset.twitchStabilityKit !== VERSION
    )
        document.documentElement.dataset.twitchStabilityKit = VERSION;
}

export const log = (...args: unknown[]): void => {
    if (CONFIG.debug) console.debug("[TwitchKit]", ...args);
};

export const isVisible = (el: Element | null | undefined): boolean => {
    if (!el?.isConnected) return false;
    const rect = el.getBoundingClientRect();
    return rect.width > 0 && rect.height > 0;
};

export function onceBody(fn: () => void): void {
    let done = false;
    let mo: MutationObserver | null = null;
    const run = () => {
        if (done || !document.body) return;
        done = true;
        mo?.disconnect();
        fn();
    };
    if (document.body) {
        run();
        return;
    }
    document.addEventListener("DOMContentLoaded", run, { once: true });
    if (document.documentElement) {
        mo = new MutationObserver(run);
        mo.observe(document.documentElement, { childList: true });
    }
}
