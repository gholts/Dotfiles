import {
    frameLooksVideoRelated,
    frameMayHostVideo,
    isElement,
    isVideo,
    shadowRootOf,
    visitElements,
} from "./dom";
import { INSTANCE_KEY, PLAYER_HINT_PATTERN, now } from "./env";
import {
    createFrameRequestId,
    hasParentFrame,
    postFrameMessage,
} from "./frames";

let activationGeneration = 0;
let consumedActivationGeneration = -1;
let lastActivationEventTime = -Infinity;
let lastDescendantActivationId: string | null = null;
let rapidClickFullscreenBlockUntil = 0;

function pointIsInsideElement(element: Element, x: number, y: number): boolean {
    const rect = element.getBoundingClientRect();
    return (
        rect.width > 0 &&
        rect.height > 0 &&
        x >= rect.left &&
        x <= rect.right &&
        y >= rect.top &&
        y <= rect.bottom
    );
}

function hasPlayerHint(element: unknown): boolean {
    if (!isElement(element)) return false;

    try {
        return PLAYER_HINT_PATTERN.test(
            [
                element.id,
                element.getAttribute("class"),
                element.getAttribute("role"),
                element.getAttribute("aria-label"),
            ]
                .filter(Boolean)
                .join(" "),
        );
    } catch {
        return false;
    }
}

function eventHitsVideo(event: MouseEvent): boolean {
    const path =
        typeof event.composedPath === "function"
            ? event.composedPath()
            : [event.target];
    if (path.some((node) => isVideo(node) || frameLooksVideoRelated(node))) {
        return true;
    }

    const roots: (Document | ShadowRoot)[] = [document];
    const seenRoots = new Set<Document | ShadowRoot>();

    while (roots.length) {
        const root = roots.pop();
        if (!root || seenRoots.has(root)) continue;
        seenRoots.add(root);

        let elements;
        try {
            elements = root.elementsFromPoint(event.clientX, event.clientY);
        } catch {
            continue;
        }

        for (const element of elements) {
            if (isVideo(element) || frameLooksVideoRelated(element)) {
                return true;
            }
            const shadowRoot = shadowRootOf(element);
            if (shadowRoot) roots.push(shadowRoot);
        }
    }

    const player = path.find((node) => hasPlayerHint(node));
    return Boolean(
        player &&
        visitElements(player as Element, (element) => {
            if (!isVideo(element) && !frameLooksVideoRelated(element)) {
                return false;
            }
            return pointIsInsideElement(element, event.clientX, event.clientY);
        }),
    );
}

export function normalizeRapidVideoClick(event: MouseEvent): void {
    if (!event.isTrusted || event.detail < 2 || !eventHitsVideo(event)) {
        return;
    }

    blockRapidClickFullscreen();
    try {
        Object.defineProperty(event, "detail", {
            configurable: true,
            enumerable: false,
            value: 1,
        });
    } catch {}
}

export function rapidClickBlocksFullscreen(): boolean {
    return now() < rapidClickFullscreenBlockUntil;
}

export function blockRapidClickFullscreen(
    requestId: string | null = null,
): void {
    rapidClickFullscreenBlockUntil = Math.max(
        rapidClickFullscreenBlockUntil,
        now() + 750,
    );
    if (!hasParentFrame()) return;
    requestId ||= createFrameRequestId();

    try {
        const parentInstance = window.parent[INSTANCE_KEY];
        if (typeof parentInstance?.blockRapidClick === "function") {
            parentInstance.blockRapidClick(requestId);
            return;
        }
    } catch {}
    postFrameMessage(window.parent, "block", requestId);
}

function propagateFrameActivation(requestId: string): void {
    if (!hasParentFrame()) return;

    try {
        const parentInstance = window.parent[INSTANCE_KEY];
        if (typeof parentInstance?.recordDescendantActivation === "function") {
            parentInstance.recordDescendantActivation(requestId);
            return;
        }
    } catch {}
    postFrameMessage(window.parent, "activate", requestId);
}

export function recordDescendantActivation(requestId: unknown): void {
    if (
        typeof requestId !== "string" ||
        requestId.length < 16 ||
        requestId.length > 200 ||
        requestId === lastDescendantActivationId
    ) {
        return;
    }

    lastDescendantActivationId = requestId;
    activationGeneration += 1;
    propagateFrameActivation(requestId);
}

export function blockVideoDoubleClick(event: MouseEvent): void {
    if (!event.isTrusted || !eventHitsVideo(event)) return;
    event.preventDefault();
    event.stopImmediatePropagation();
}

export function recordUserActivation(event: UIEvent): void {
    if (!event.isTrusted) return;

    if (event.type === "click") {
        if (
            event.detail !== 0 ||
            event.timeStamp - lastActivationEventTime < 1000
        ) {
            return;
        }
    }

    activationGeneration += 1;
    lastActivationEventTime = event.timeStamp;
    if (hasParentFrame() && frameMayHostVideo()) {
        propagateFrameActivation(createFrameRequestId());
    }
}

export function consumeFullscreenPermission(): boolean {
    try {
        if (rapidClickBlocksFullscreen()) return false;
        if ("fullscreenEnabled" in document && !document.fullscreenEnabled) {
            return false;
        }

        if (navigator.userActivation) {
            if (!navigator.userActivation.isActive) return false;
        } else if (activationGeneration === 0) {
            return false;
        }

        if (consumedActivationGeneration === activationGeneration) {
            return false;
        }
        consumedActivationGeneration = activationGeneration;
        return true;
    } catch {
        return false;
    }
}
