import { CONFIG } from "./config";
import { cleanUiElements } from "./clean-ui";
import { optimizeAnimatedNumbers } from "./counters";
import { injectCleanerCss, injectRuntimeCss } from "./css";
import { markRuntime } from "./env";
import { clickBackToLive, clickContentGate } from "./live";
import { ensurePiPButton } from "./pip";
import { bindVideos, resumeVideo } from "./playback";
import { getMainVideo, getPlayerRoot } from "./player";
import { claimPoints } from "./points";
import { burstQuality } from "./quality";
import { updateRewind } from "./rewind";
import { updateSevenTV } from "./seventv";
import { requestWakeLock } from "./wake-lock";

const CHAT_MUTATION_SELECTOR =
    '.chat-room, .chat-list, .video-chat__message-list-wrapper, [data-a-target="chat-container"], [data-test-selector="chat-scrollable-area__message-container"]';

let domScheduled = false;
let lastDomRun = 0;

export function runDomWork(): void {
    updateRewind();
    updateSevenTV();
    optimizeAnimatedNumbers();
    markRuntime();
    injectRuntimeCss();
    injectCleanerCss();
    ensurePiPButton();
    bindVideos();
    cleanUiElements();
    claimPoints();
    if (getPlayerRoot()) {
        clickBackToLive();
        clickContentGate();
    }
}

export function scheduleDomWork(): void {
    if (domScheduled) return;
    domScheduled = true;
    const delay = Math.max(0, CONFIG.domCooldownMs - (Date.now() - lastDomRun));
    window.setTimeout(() => {
        window.requestAnimationFrame(() => {
            domScheduled = false;
            lastDomRun = Date.now();
            runDomWork();
        });
    }, delay);
}

export function onPageActivity(): void {
    scheduleDomWork();
    if (getMainVideo()) {
        burstQuality(8000);
        window.setTimeout(resumeVideo, 150);
        requestWakeLock();
    }
}

function mutationTarget(mutation: MutationRecord): Element | null {
    const target = mutation.target;
    if (target?.nodeType === Node.ELEMENT_NODE) return target as Element;
    return target?.parentElement || null;
}

export function hasNonChatMutation(mutations: MutationRecord[]): boolean {
    return mutations.some((mutation) => {
        const target = mutationTarget(mutation);
        if (!target?.closest) return true;
        if (
            target.closest(CHAT_MUTATION_SELECTOR) &&
            !target.closest('[data-test-selector="community-points-summary"]')
        )
            return false;
        return (
            [...mutation.addedNodes, ...mutation.removedNodes].some(
                (node) => node.nodeType === 1,
            ) || !!target.closest("button")
        );
    });
}
