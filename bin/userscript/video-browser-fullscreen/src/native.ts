import { rapidClickBlocksFullscreen } from "./activation";
import { isVideoRelated } from "./dom";
import type { FrameElement } from "./dom";
import {
    createFrameRequestId,
    hasParentFrame,
    postFrameMessage,
} from "./frames";
import type { StyledElement } from "./styles";
import { enterViewportFullscreen } from "./viewport";

interface ViewerReport {
    frame: Element;
    viewer: boolean;
}

interface PendingConversion {
    target: Element;
    timer: ReturnType<typeof setTimeout>;
}

export const nativeFullscreenGetters: (() => unknown)[] = [];

let convertingNativeFullscreen = false;
let pendingNativeConversion: PendingConversion | null = null;
let viewerReport: ViewerReport | null = null;

const nativeDocumentExitFullscreen = Document.prototype.exitFullscreen;
const nativeDocumentWebkitExitFullscreen =
    Document.prototype.webkitExitFullscreen;
const nativeDocumentWebkitCancelFullScreen =
    Document.prototype.webkitCancelFullScreen;
const nativeVideoPresentationModeGetter =
    typeof HTMLVideoElement === "function"
        ? Object.getOwnPropertyDescriptor(
              HTMLVideoElement.prototype,
              "webkitPresentationMode",
          )?.get
        : undefined;

function nativeFullscreenElement(): Element | null {
    for (const getter of nativeFullscreenGetters) {
        try {
            const value = getter.call(document);
            if (value) return value as Element;
        } catch {}
    }
    return null;
}

function exitNativeDocumentFullscreen(): Promise<unknown> | null {
    const methods = [
        nativeDocumentExitFullscreen,
        nativeDocumentWebkitExitFullscreen,
        nativeDocumentWebkitCancelFullScreen,
    ];

    for (const method of methods) {
        if (typeof method !== "function") continue;
        try {
            return Promise.resolve(method.call(document));
        } catch {}
    }
    return null;
}

function isNativeVideoViewer(element: Element | null | undefined): boolean {
    if (element?.localName !== "video") return false;

    try {
        return nativeVideoPresentationModeGetter!.call(element) === "inline";
    } catch {
        return false;
    }
}

function nativeVideoViewerState(target: Element): boolean | null {
    if (typeof nativeVideoPresentationModeGetter !== "function") {
        return false;
    }

    let element: Element | null = target;
    for (let depth = 0; element && depth < 16; depth += 1) {
        if (isNativeVideoViewer(element)) return true;
        if (element.localName !== "iframe" && element.localName !== "frame") {
            return false;
        }

        let childDocument: Document | null = null;
        try {
            childDocument = (element as FrameElement).contentDocument;
        } catch {}
        if (!childDocument) return null;

        try {
            element =
                childDocument.fullscreenElement ||
                childDocument.webkitFullscreenElement ||
                null;
        } catch {
            return null;
        }
    }
    return false;
}

function reportNativeVideoViewer(viewer: boolean): void {
    if (!hasParentFrame()) return;

    const action = viewer ? "viewer-on" : "viewer-off";
    const requestId = createFrameRequestId();
    let current: Window = window;
    for (let depth = 0; depth < 16; depth += 1) {
        let parent;
        try {
            parent = current.parent;
        } catch {
            return;
        }
        if (!parent || parent === current) return;
        postFrameMessage(parent, action, requestId);
        current = parent;
    }
}

export function recordViewerReport(frame: Element, viewer: boolean): void {
    viewerReport = { frame, viewer };
    if (pendingNativeConversion?.target === frame) {
        resolvePendingNativeConversion(viewer);
    }
}

function cancelPendingNativeConversion(): void {
    if (!pendingNativeConversion) return;
    clearTimeout(pendingNativeConversion.timer);
    pendingNativeConversion = null;
}

function deferNativeConversion(target: Element): void {
    if (pendingNativeConversion?.target === target) return;
    cancelPendingNativeConversion();
    pendingNativeConversion = {
        target,
        timer: setTimeout(() => resolvePendingNativeConversion(null), 300),
    };
}

function resolvePendingNativeConversion(viewer: boolean | null): void {
    const pending = pendingNativeConversion;
    if (!pending) return;
    cancelPendingNativeConversion();
    if (!viewer && nativeFullscreenElement() === pending.target) {
        startNativeConversion(pending.target);
    }
}

function startNativeConversion(target: Element): boolean {
    const exitPromise = exitNativeDocumentFullscreen();
    if (!exitPromise) return false;

    convertingNativeFullscreen = true;
    exitPromise
        .catch(() => {})
        .then(() => {
            if (!nativeFullscreenElement() && !rapidClickBlocksFullscreen()) {
                enterViewportFullscreen(target as StyledElement);
            }
        })
        .finally(() => {
            convertingNativeFullscreen = false;
        });
    return true;
}

function convertNativeFullscreen(): boolean {
    if (convertingNativeFullscreen) return false;

    const target = nativeFullscreenElement();
    if (!target || !isVideoRelated(target)) return false;

    let viewer = nativeVideoViewerState(target);
    if (viewer !== null) {
        reportNativeVideoViewer(viewer);
    } else if (viewerReport?.frame === target) {
        viewer = viewerReport.viewer;
    }
    if (viewer) return false;
    if (viewer === null) {
        deferNativeConversion(target);
        return false;
    }
    return startNativeConversion(target);
}

export function handleNativeFullscreenChange(event: Event): void {
    if (!event.isTrusted) return;
    if (!nativeFullscreenElement()) {
        viewerReport = null;
        cancelPendingNativeConversion();
    }
    if (convertingNativeFullscreen || convertNativeFullscreen()) {
        event.stopImmediatePropagation();
    }
}
