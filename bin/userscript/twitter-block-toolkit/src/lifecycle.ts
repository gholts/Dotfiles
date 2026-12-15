import { patchAuthHeaders } from "./auth";
import { syncBulkPanel } from "./components/bulk-panel";
import { addPostBlockButton } from "./components/post-button";
import { addRowBlockButton } from "./components/row-button";
import {
    BLOCKED_PROFILE_SCREEN_ATTR,
    HIDDEN_ROW_ATTR,
    INSTANCE_MARK,
    PANEL_ID,
    POST_BUTTON_ATTR,
    POST_SLOT_ATTR,
    ROW_ACTIONS_ATTR,
    ROW_BUTTON_ATTR,
    STYLE_ID,
    SUPPRESSED_NOTICE_ATTR,
    TOAST_ID,
    USER_CELL,
    VIEW_POSTS_CLICKED_ATTR,
} from "./constants";
import {
    bypassBlockedProfileScreen,
    cancelVisibleUnblockConfirmations,
    installUnblockGuard,
    suppressBlockNotices,
} from "./guards";
import { pages } from "./pages";
import type { BulkSurface } from "./pages/types";
import { registerMenu, unregisterMenu } from "./settings";
import { bulk, instance, pageWindow, previousInstance } from "./state";
import { injectStyles } from "./styles";
import { toastTimer } from "./toast";

function scanPage(): void {
    if (instance.disposed) return;
    instance.scanFrameId = 0;
    injectStyles();
    cancelVisibleUnblockConfirmations();
    bypassBlockedProfileScreen();
    suppressBlockNotices();

    let surface: BulkSurface | null = null;
    for (const page of pages) {
        if (!page.match(location.pathname)) continue;
        for (const article of page.posts?.() ?? []) {
            addPostBlockButton(article);
        }
        for (const root of page.rows?.() ?? []) {
            for (const cell of root.querySelectorAll(USER_CELL)) {
                addRowBlockButton(cell, Boolean(page.hideBlockedRows));
            }
        }
        surface ||= page.bulk?.() ?? null;
    }
    syncBulkPanel(surface);
}

function scheduleScan(): void {
    if (instance.disposed || instance.scanFrameId) return;
    instance.scanFrameId = pageWindow.requestAnimationFrame(scanPage);
}

function startUi(): void {
    if (instance.disposed) return;
    instance.domReadyHandler = null;
    installUnblockGuard();
    registerMenu(scheduleScan);
    scanPage();
    instance.observer = new MutationObserver(scheduleScan);
    instance.observer.observe(document.documentElement, {
        childList: true,
        subtree: true,
    });
}

function cleanupInjectedUi(): void {
    for (const element of document.querySelectorAll(
        `[${POST_SLOT_ATTR}], [${POST_BUTTON_ATTR}], [${ROW_BUTTON_ATTR}]`,
    )) {
        element.remove();
    }
    for (const element of document.querySelectorAll(
        `[${ROW_ACTIONS_ATTR}], [${HIDDEN_ROW_ATTR}], [${BLOCKED_PROFILE_SCREEN_ATTR}], [${VIEW_POSTS_CLICKED_ATTR}], [${SUPPRESSED_NOTICE_ATTR}]`,
    )) {
        element.removeAttribute(ROW_ACTIONS_ATTR);
        element.removeAttribute(HIDDEN_ROW_ATTR);
        element.removeAttribute(BLOCKED_PROFILE_SCREEN_ATTR);
        element.removeAttribute(VIEW_POSTS_CLICKED_ATTR);
        element.removeAttribute(SUPPRESSED_NOTICE_ATTR);
    }
    document.getElementById(PANEL_ID)?.remove();
    document.getElementById(STYLE_ID)?.remove();
    document.getElementById(TOAST_ID)?.remove();
}

export function disposeInstance(): void {
    if (instance.disposed) return;
    instance.disposed = true;
    bulk.cancelled = true;
    pageWindow.clearTimeout(toastTimer);
    unregisterMenu();

    if (instance.scanFrameId) {
        pageWindow.cancelAnimationFrame(instance.scanFrameId);
        instance.scanFrameId = 0;
    }
    instance.observer?.disconnect();
    instance.observer = null;

    if (instance.domReadyHandler) {
        document.removeEventListener(
            "DOMContentLoaded",
            instance.domReadyHandler,
        );
        instance.domReadyHandler = null;
    }
    if (instance.unblockGuardHandler) {
        document.removeEventListener(
            "click",
            instance.unblockGuardHandler,
            true,
        );
        instance.unblockGuardHandler = null;
    }

    if (pageWindow[INSTANCE_MARK] === instance) {
        cleanupInjectedUi();
        delete pageWindow[INSTANCE_MARK];
    }
}

export function initialize(): void {
    try {
        previousInstance?.dispose?.();
    } catch (error) {
        console.warn("[XBlockToolkit] Previous instance cleanup failed", error);
    }

    cleanupInjectedUi();
    pageWindow[INSTANCE_MARK] = instance;
    patchAuthHeaders();

    if (document.readyState === "loading") {
        instance.domReadyHandler = startUi;
        document.addEventListener("DOMContentLoaded", startUi, {
            once: true,
        });
    } else {
        startUi();
    }
}
