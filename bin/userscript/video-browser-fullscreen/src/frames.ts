import {
    blockRapidClickFullscreen,
    recordDescendantActivation,
} from "./activation";
import { composedContains, isFrameElement, visitElements } from "./dom";
import type { FrameElement } from "./dom";
import { FRAME_MESSAGE_KEY, INSTANCE_KEY } from "./env";
import { recordViewerReport } from "./native";
import {
    active,
    enterViewportFullscreen,
    exitViewportFullscreen,
} from "./viewport";

let frameRequestCounter = 0;

export function createFrameRequestId(): string {
    frameRequestCounter += 1;

    try {
        return `${crypto.randomUUID()}:${frameRequestCounter}`;
    } catch {
        return `${Date.now()}:${Math.random()}:${frameRequestCounter}`;
    }
}

export function postFrameMessage(
    destination: Window | null | undefined,
    action: string,
    requestId: string | null | undefined,
): void {
    if (!destination || !requestId) return;

    try {
        destination.postMessage(
            {
                [FRAME_MESSAGE_KEY]: true,
                action,
                requestId,
            },
            "*",
        );
    } catch {}
}

export function hasParentFrame(): boolean {
    try {
        return window.parent !== window;
    } catch {
        return true;
    }
}

export function findFrameElement(sourceWindow: unknown): FrameElement | null {
    let match = null as FrameElement | null;

    visitElements(document, (element) => {
        if (!isFrameElement(element)) return false;

        try {
            if (element.contentWindow !== sourceWindow) return false;
        } catch {
            return false;
        }
        match = element;
        return true;
    });
    return match;
}

export function frameContainingWindow(
    source: MessageEventSource | null,
): FrameElement | null {
    let current = source as Window | null;
    for (let depth = 0; current && depth < 16; depth += 1) {
        let parent;
        try {
            parent = current.parent;
        } catch {
            return null;
        }
        if (parent === window) return findFrameElement(current);
        if (!parent || parent === current) return null;
        current = parent;
    }
    return null;
}

function allowAttributeEnablesFullscreen(value: unknown): boolean {
    for (const directive of String(value || "").split(";")) {
        const tokens = directive.trim().toLowerCase().split(/\s+/);
        if (tokens[0] !== "fullscreen") continue;
        return !tokens.slice(1).some((token) => /^['"]?none['"]?$/.test(token));
    }
    return false;
}

function frameCanFullscreen(frame: unknown): boolean {
    if (!isFrameElement(frame)) return false;
    if (
        typeof HTMLFrameElement === "function" &&
        frame instanceof HTMLFrameElement
    ) {
        return true;
    }

    try {
        if ((frame as HTMLIFrameElement).allowFullscreen) return true;
        if (
            allowAttributeEnablesFullscreen((frame as HTMLIFrameElement).allow)
        ) {
            return true;
        }

        const childDocument = frame.contentDocument;
        return Boolean(
            childDocument && childDocument.fullscreenEnabled !== false,
        );
    } catch {
        return false;
    }
}

function frameEnterIsAuthorized(frame: FrameElement): boolean {
    try {
        const root = (frame.getRootNode?.() || document) as
            Document | ShadowRoot;
        if (root.activeElement !== frame) return false;

        if (navigator.userActivation) {
            return navigator.userActivation.isActive;
        }
        return Boolean(frame.contentDocument?.fullscreenElement);
    } catch {
        return false;
    }
}

export function requestAncestorEscape(
    requestId = createFrameRequestId(),
): boolean {
    if (!hasParentFrame()) return false;

    try {
        const parentInstance = window.parent[INSTANCE_KEY];
        if (typeof parentInstance?.escapeFromDescendant === "function") {
            return Boolean(
                parentInstance.escapeFromDescendant(window, requestId),
            );
        }
    } catch {}
    postFrameMessage(window.parent, "escape", requestId);
    return false;
}

function escapeFromFrame(frame: Element, requestId?: string): boolean {
    if (active && composedContains(active.target, frame)) {
        exitViewportFullscreen();
        return true;
    }
    return requestAncestorEscape(requestId);
}

export function escapeFromDescendant(
    childWindow: unknown,
    requestId?: string,
): boolean {
    const frame = findFrameElement(childWindow);
    if (!frame) return false;
    return escapeFromFrame(frame, requestId);
}

export function handleFrameMessage(event: MessageEvent): void {
    const data = event.data;
    if (
        !data ||
        data[FRAME_MESSAGE_KEY] !== true ||
        typeof data.action !== "string" ||
        typeof data.requestId !== "string" ||
        data.requestId.length < 16 ||
        data.requestId.length > 200
    ) {
        return;
    }

    if (data.action === "viewer-on" || data.action === "viewer-off") {
        const frame = frameContainingWindow(event.source);
        if (frame) recordViewerReport(frame, data.action === "viewer-on");
        return;
    }

    if (
        data.action === "activate" ||
        data.action === "block" ||
        data.action === "escape" ||
        data.action === "enter"
    ) {
        const frame = findFrameElement(event.source);
        if (!frame) return;
        if (data.action === "escape") {
            escapeFromFrame(frame, data.requestId);
            return;
        }
        if (!frameEnterIsAuthorized(frame)) return;
        if (data.action === "activate") {
            recordDescendantActivation(data.requestId);
            return;
        }
        if (data.action === "block") {
            blockRapidClickFullscreen(data.requestId);
            return;
        }
        if (!frameCanFullscreen(frame)) return;
        enterViewportFullscreen(frame, {
            childWindow: event.source as Window | null,
            frameRequestId: data.requestId,
        });
        return;
    }

    if (
        data.action === "exit-up" &&
        active?.childWindow === event.source &&
        active.frameRequestId === data.requestId
    ) {
        exitViewportFullscreen({
            notifyChild: false,
            notifyParent: true,
        });
        return;
    }

    if (
        data.action === "exit-down" &&
        event.source === window.parent &&
        active?.frameRequestId === data.requestId
    ) {
        exitViewportFullscreen({
            notifyChild: true,
            notifyParent: false,
        });
    }
}
