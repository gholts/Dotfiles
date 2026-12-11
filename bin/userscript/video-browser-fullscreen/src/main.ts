import {
    blockRapidClickFullscreen,
    blockVideoDoubleClick,
    normalizeRapidVideoClick,
    recordDescendantActivation,
    recordUserActivation,
} from "./activation";
import { visitVideos } from "./dom";
import { INSTANCE_KEY } from "./env";
import {
    escapeFromDescendant,
    handleFrameMessage,
    requestAncestorEscape,
} from "./frames";
import { ensureInlinePlayback, observeRoot, startObserver } from "./inline";
import { handleNativeFullscreenChange } from "./native";
import { installFullscreenPatches, patchAttachShadow } from "./patches";
import { ensureStyles } from "./styles";
import { active, exitViewportFullscreen } from "./viewport";

function start(): void {
    if (!/Mac/i.test(navigator.platform) || navigator.maxTouchPoints > 1) {
        return;
    }

    if (window[INSTANCE_KEY]) return;

    try {
        Object.defineProperty(window, INSTANCE_KEY, {
            configurable: true,
            value: Object.freeze({
                blockRapidClick: (requestId: string | null) =>
                    blockRapidClickFullscreen(requestId),
                escapeFromDescendant: (
                    childWindow: unknown,
                    requestId?: string,
                ) => escapeFromDescendant(childWindow, requestId),
                exit: () => exitViewportFullscreen(),
                hasVideo: () => visitVideos(document, () => true),
                recordDescendantActivation: (requestId: unknown) =>
                    recordDescendantActivation(requestId),
            }),
        });
    } catch {
        return;
    }

    installFullscreenPatches();

    ensureStyles(document);
    ensureInlinePlayback(document.documentElement);

    startObserver();
    patchAttachShadow();
    observeRoot(document);

    if (typeof PointerEvent === "function") {
        window.addEventListener("pointerdown", recordUserActivation, {
            capture: true,
            passive: true,
        });
    } else {
        window.addEventListener("mousedown", recordUserActivation, {
            capture: true,
            passive: true,
        });
        window.addEventListener("touchstart", recordUserActivation, {
            capture: true,
            passive: true,
        });
    }
    window.addEventListener("keydown", recordUserActivation, {
        capture: true,
        passive: true,
    });
    window.addEventListener("click", recordUserActivation, {
        capture: true,
        passive: true,
    });

    document.addEventListener(
        "keydown",
        (event) => {
            if (
                event.key !== "Escape" ||
                !event.isTrusted ||
                event.isComposing ||
                event.keyCode === 229
            ) {
                return;
            }

            if (active) {
                event.preventDefault();
                event.stopImmediatePropagation();
                exitViewportFullscreen();
                return;
            }
            if (requestAncestorEscape()) {
                event.preventDefault();
                event.stopImmediatePropagation();
            }
        },
        true,
    );

    for (const type of ["mousedown", "mouseup", "click"] as const) {
        window.addEventListener(type, normalizeRapidVideoClick, {
            capture: true,
            passive: true,
        });
    }
    window.addEventListener("dblclick", blockVideoDoubleClick, {
        capture: true,
        passive: false,
    });
    window.addEventListener("message", handleFrameMessage, true);
    window.addEventListener("pagehide", () => {
        exitViewportFullscreen();
    });

    document.addEventListener(
        "fullscreenchange",
        handleNativeFullscreenChange,
        true,
    );
    document.addEventListener(
        "webkitfullscreenchange",
        handleNativeFullscreenChange,
        true,
    );
}

start();
