import { patchAuthHeaders } from "./auth";
import { ensureBulkPanel } from "./bulk";
import {
    BLOCKED_PROFILE_SCREEN_ATTR,
    HIDDEN_SUGGESTION_ATTR,
    INSTANCE_MARK,
    PANEL_ID,
    POST_BUTTON_ATTR,
    POST_BUTTON_WRAPPER_ATTR,
    STYLE_ID,
    SUGGESTION_ACTIONS_ATTR,
    SUGGESTION_BLOCK_ATTR,
    SUPPRESSED_NOTICE_ATTR,
    TOAST_ID,
    VIEW_POSTS_CLICKED_ATTR,
} from "./constants";
import {
    bypassBlockedProfileScreen,
    cancelVisibleUnblockConfirmations,
    installUnblockGuard,
    suppressBlockNotices,
} from "./guards";
import { addPostBlockButton } from "./posts";
import { bulk, instance, pageWindow, previousInstance } from "./state";
import { injectStyles } from "./styles";
import { addSuggestionBlockButton } from "./suggestions";
import { toastTimer } from "./toast";

function scanPage(): void {
    if (instance.disposed) return;
    instance.scanFrameId = 0;
    injectStyles();
    cancelVisibleUnblockConfirmations();
    bypassBlockedProfileScreen();
    suppressBlockNotices();
    for (const article of document.querySelectorAll(
        'article[data-testid="tweet"]',
    )) {
        addPostBlockButton(article);
    }
    for (const cell of document.querySelectorAll('[data-testid="UserCell"]')) {
        addSuggestionBlockButton(cell);
    }
    ensureBulkPanel();
}

function scheduleScan(): void {
    if (instance.disposed || instance.scanFrameId) return;
    instance.scanFrameId = pageWindow.requestAnimationFrame(scanPage);
}

function startUi(): void {
    if (instance.disposed) return;
    if (!document.documentElement) {
        pageWindow.setTimeout(startUi, 0);
        return;
    }
    instance.domReadyHandler = null;
    installUnblockGuard();
    scanPage();
    instance.observer = new MutationObserver(scheduleScan);
    instance.observer.observe(document.documentElement, {
        childList: true,
        subtree: true,
    });
}

function cleanupInjectedUi(): void {
    for (const element of document.querySelectorAll(
        `[${POST_BUTTON_WRAPPER_ATTR}], [${POST_BUTTON_ATTR}], [${SUGGESTION_BLOCK_ATTR}]`,
    )) {
        element.remove();
    }
    for (const element of document.querySelectorAll(
        `[${SUGGESTION_ACTIONS_ATTR}], [${HIDDEN_SUGGESTION_ATTR}], [${BLOCKED_PROFILE_SCREEN_ATTR}], [${VIEW_POSTS_CLICKED_ATTR}], [${SUPPRESSED_NOTICE_ATTR}]`,
    )) {
        element.removeAttribute(SUGGESTION_ACTIONS_ATTR);
        element.removeAttribute(HIDDEN_SUGGESTION_ATTR);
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
