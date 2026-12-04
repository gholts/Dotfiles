import { CONFIG } from "./config";
import { isVisible, log } from "./env";
import { getPlayerRoot } from "./player";
import { burstQuality } from "./quality";
import { isRewindActive } from "./rewind";

const backToLivePatterns = [
    /\bback\s+to\s+live\b/,
    /\breturn\s+to\s+live\b/,
    /\bgo\s+to\s+live\b/,
    /voltar.*(live|vivo)/,
    /retour.*direct/,
    /zur[uü]ck.*live/,
    /volver.*(live|directo|vivo)/,
    /regresar.*(live|directo|vivo)/,
    /戻る.*(ライブ|live)/,
    /返回.*(直播|live)/,
];
const blockWords = [
    "clip",
    "settings",
    "config",
    "follow",
    "subscribe",
    "chat",
    "share",
];
const gateSelectors = [
    '[data-a-target="content-classification-gate-overlay-start-watching-button"]',
    '[data-a-target="player-overlay-content-gate"] button:not([disabled])',
];

let lastLiveClick = 0;
let lastGateClick = 0;

export function clickBackToLive(): void {
    if (!CONFIG.autoBackToLive || isRewindActive()) return;
    const now = Date.now();
    if (now - lastLiveClick < CONFIG.liveCooldownMs) return;

    const root = getPlayerRoot();
    if (!root) return;
    if (root.querySelector('[data-a-target="player-seekbar"]')) return;

    for (const button of root.querySelectorAll("button")) {
        if (button.disabled) continue;
        const label =
            `${button.textContent || ""} ${button.getAttribute("aria-label") || ""} ${button.dataset?.aTarget || ""}`.toLowerCase();
        if (
            label.length > 90 ||
            blockWords.some((word) => label.includes(word))
        )
            continue;
        if (
            button.dataset?.aTarget?.includes("back-to-live") ||
            backToLivePatterns.some((pattern) => pattern.test(label))
        ) {
            if (!isVisible(button)) continue;
            lastLiveClick = now;
            button.click();
            burstQuality(4000);
            log("back to live");
            return;
        }
    }
}

export function clickContentGate(): void {
    if (!CONFIG.autoStartWatching) return;
    const now = Date.now();
    if (now - lastGateClick < CONFIG.gateCooldownMs) return;
    const root = getPlayerRoot();
    if (!root) return;

    for (const selector of gateSelectors) {
        const button = root.querySelector<HTMLButtonElement>(selector);
        if (button && !button.disabled && isVisible(button)) {
            lastGateClick = now;
            button.click();
            log("content gate");
            return;
        }
    }
}
