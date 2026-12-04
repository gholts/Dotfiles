import { loadConfig } from "./config";
import { injectCleanerCss, injectRuntimeCss } from "./css";
import {
    hasNonChatMutation,
    onPageActivity,
    runDomWork,
    scheduleDomWork,
} from "./dom";
import {
    claimRuntime,
    isChatEmbed,
    isDocumentHidden,
    isEmbed,
    isFrame,
    markRuntime,
    onceBody,
    pageGlobal,
} from "./env";
import { registerMenuCommands } from "./menu";
import {
    noteDocumentHidden,
    notePlayerInput,
    updatePiPKeepalive,
} from "./playback";
import { PLAYER_ROOT_SELECTOR, getMainVideo, getPlayerRoot } from "./player";
import { burstQuality } from "./quality";
import { cancelSeek, initRewind, seekBy, updateRewind } from "./rewind";
import { isSevenTVConnected, updateSevenTV } from "./seventv";
import { releaseWakeLock, requestWakeLock } from "./wake-lock";

function patchNavigation(): void {
    let pageHistory: History = history;
    try {
        pageHistory = pageGlobal.history || history;
    } catch {}
    for (const name of ["pushState", "replaceState"] as const) {
        const original = pageHistory[name] as History["pushState"] & {
            __twitchKitPatched?: boolean;
        };
        if (original?.__twitchKitPatched) continue;
        const wrapped = function wrappedHistoryState(
            this: History,
            ...args: Parameters<History["pushState"]>
        ) {
            const result = original.apply(this, args);
            updateRewind();
            window.setTimeout(onPageActivity, 0);
            return result;
        };
        Object.defineProperty(wrapped, "__twitchKitPatched", { value: true });
        pageHistory[name] = wrapped;
    }
    window.addEventListener(
        "popstate",
        () => {
            updateRewind();
            onPageActivity();
        },
        true,
    );
}

function onKeyDown(event: KeyboardEvent): void {
    const target = event.target as HTMLElement | null;
    if (
        target?.isContentEditable ||
        ["INPUT", "TEXTAREA", "SELECT"].includes(target?.tagName ?? "")
    )
        return;
    if (
        event.defaultPrevented ||
        event.isComposing ||
        event.metaKey ||
        event.ctrlKey ||
        event.altKey
    )
        return;
    if (
        (event.key === "ArrowLeft" || event.key === "ArrowRight") &&
        !event.shiftKey
    ) {
        const root = getPlayerRoot();
        if (
            target !== document.body &&
            target !== document.documentElement &&
            !root?.contains(target)
        )
            return;
        if (
            target?.closest?.(
                '[contenteditable], [role="textbox"], [role="slider"], [role="menu"], [role="dialog"], button[aria-expanded="true"]',
            )
        )
            return;
        if (seekBy(event.key === "ArrowLeft" ? -10 : 10)) {
            event.preventDefault();
            event.stopImmediatePropagation();
        }
        return;
    }
    cancelSeek();
    if (event.key === " " || event.key?.toLowerCase() === "k")
        if (getMainVideo()) notePlayerInput();
}

export function startKit(): void {
    loadConfig();
    if (isChatEmbed || (isFrame && !isEmbed)) return;
    if (!claimRuntime()) return;
    markRuntime();
    initRewind();

    injectRuntimeCss();
    injectCleanerCss();
    patchNavigation();
    registerMenuCommands();

    document.addEventListener(
        "pointerdown",
        (event) => {
            if (
                (event.target as Element | null)?.closest?.(
                    PLAYER_ROOT_SELECTOR,
                )
            ) {
                cancelSeek();
                notePlayerInput();
            }
        },
        true,
    );

    document.addEventListener(
        "pointerover",
        (event) => {
            if (
                (event.target as Element | null)?.closest?.(
                    PLAYER_ROOT_SELECTOR,
                ) &&
                !(event.relatedTarget as Element | null)?.closest?.(
                    PLAYER_ROOT_SELECTOR,
                )
            )
                scheduleDomWork();
        },
        true,
    );

    document.addEventListener("keydown", onKeyDown, true);

    window.addEventListener(
        "visibilitychange",
        () => {
            if (isDocumentHidden()) {
                noteDocumentHidden();
                updatePiPKeepalive();
                releaseWakeLock();
                return;
            }
            updatePiPKeepalive();
            onPageActivity();
        },
        true,
    );

    window.addEventListener("focus", onPageActivity, true);
    window.addEventListener("resize", scheduleDomWork, true);
    window.addEventListener("pageshow", onPageActivity, true);
    window.addEventListener("pagehide", releaseWakeLock, true);
    window.addEventListener("load", onPageActivity, { once: true });

    onceBody(() => {
        runDomWork();
        burstQuality(12000);
        requestWakeLock();

        const observer = new MutationObserver((mutations) => {
            if (!isSevenTVConnected()) updateSevenTV();
            if (hasNonChatMutation(mutations)) scheduleDomWork();
        });
        observer.observe(document.body, { childList: true, subtree: true });
        window.setInterval(onPageActivity, 30000);
    });
}
