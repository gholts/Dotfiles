import {
    composedContains,
    focusedElement,
    frameLooksVideoRelated,
    isElement,
    isFrameElement,
    isVideo,
    visitElements,
    visitVideos,
} from "./dom";
import { MAX_Z_INDEX, ROOT_ATTR, TARGET_ATTR } from "./env";
import {
    createFrameRequestId,
    hasParentFrame,
    postFrameMessage,
} from "./frames";
import { forceInlinePlayback } from "./inline";
import { isPopoverOpen, putInTopLayer, restorePopover } from "./popover";
import type { PopoverState } from "./popover";
import {
    attributeSnapshot,
    ensureStyles,
    restoreAttribute,
    restoreStyles,
    saveAndSetStyles,
} from "./styles";
import type { AttributeSnapshot, SavedStyle, StyledElement } from "./styles";

type ScrollPosition = [Window | Element, number, number];

export interface FrameLink {
    childWindow: Window | null;
    frameRequestId: string;
}

export interface FullscreenState {
    popover: PopoverState | null;
    rootAttribute: AttributeSnapshot;
    root: Node;
    target: StyledElement;
    targetAttribute: AttributeSnapshot;
    targetStyles: SavedStyle[];
    videoAttributes: Map<HTMLVideoElement, AttributeSnapshot>;
    childWindow: Window | null;
    focusBefore: Element | null;
    frameLoadListener: (() => void) | null;
    pageKey: string;
    popoverToggleListener: (() => void) | null;
    scrollLock: string;
    scrollPositions: ScrollPosition[];
    frameRequestId: string | null;
    wholeDocument: boolean;
}

const FULLSCREEN_STYLES: Record<string, string> = {
    "background-color": "#000",
    border: "0",
    "border-radius": "0",
    bottom: "0",
    "box-sizing": "border-box",
    height: "100dvh",
    left: "0",
    margin: "0",
    "max-height": "none",
    "max-width": "none",
    "min-height": "0",
    "min-width": "0",
    overflow: "hidden",
    "overscroll-behavior": "contain",
    padding: "0",
    position: "fixed",
    right: "0",
    top: "0",
    transform: "none",
    width: "100vw",
    "z-index": MAX_Z_INDEX,
};

export let active: FullscreenState | null = null;
let styleObserver: MutationObserver | null = null;

function maintainFullscreenStyles(state: FullscreenState): void {
    for (const item of state.targetStyles) {
        const currentValue = state.target.style.getPropertyValue(item.property);
        const currentPriority = state.target.style.getPropertyPriority(
            item.property,
        );

        if (
            currentValue === item.appliedValue &&
            currentPriority === item.appliedPriority
        ) {
            continue;
        }

        item.value = currentValue;
        item.priority = currentPriority;
        state.target.style.setProperty(
            item.property,
            item.fullscreenValue,
            "important",
        );
        item.appliedValue = state.target.style.getPropertyValue(item.property);
        item.appliedPriority = state.target.style.getPropertyPriority(
            item.property,
        );
    }
}

function observeFullscreenStyles(state: FullscreenState): void {
    styleObserver?.disconnect();
    styleObserver = new MutationObserver(() => {
        if (active === state) maintainFullscreenStyles(state);
    });

    try {
        styleObserver.observe(state.target, {
            attributeFilter: ["style"],
            attributes: true,
        });
    } catch {
        styleObserver = null;
    }
}

function viewportScrollLock(): string {
    try {
        const rootStyle = getComputedStyle(document.documentElement);
        if (
            document.body &&
            rootStyle.overflowX === "visible" &&
            rootStyle.overflowY === "visible"
        ) {
            return "body";
        }
        if (
            document.body &&
            getComputedStyle(document.body).overflowY !== "visible"
        ) {
            return "root body";
        }
    } catch {}
    return "root";
}

function currentPageKey(): string {
    return location.pathname + location.search;
}

function captureScrollPositions(target: Element): ScrollPosition[] {
    const positions: ScrollPosition[] = [
        [window, window.scrollX, window.scrollY],
    ];
    let element: Element | null = target;

    while (element) {
        if (
            element !== document.scrollingElement &&
            (element.scrollHeight > element.clientHeight ||
                element.scrollWidth > element.clientWidth)
        ) {
            positions.push([element, element.scrollLeft, element.scrollTop]);
        }
        element =
            element.assignedSlot ||
            element.parentElement ||
            (element as { getRootNode(): Partial<ShadowRoot> }).getRootNode?.()
                .host ||
            null;
    }
    return positions;
}

function restoreScrollPositions(positions: ScrollPosition[]): void {
    for (const [element, left, top] of positions) {
        try {
            if (element === window) {
                window.scrollTo({ behavior: "instant", left, top });
            } else if ((element as Element).isConnected) {
                (element as Element).scrollLeft = left;
                (element as Element).scrollTop = top;
            }
        } catch {}
    }
}

function focusFullscreenPlayer(state: FullscreenState): void {
    if (active !== state) return;

    let focusTarget = null as Element | null;
    visitVideos(state.target, (video) => {
        focusTarget = video;
        return !video.paused;
    });
    if (!focusTarget) {
        visitElements(state.target, (element) => {
            if (!frameLooksVideoRelated(element)) return false;
            focusTarget = element;
            return true;
        });
    }
    try {
        ((focusTarget || state.target) as HTMLElement).focus({
            preventScroll: true,
        });
    } catch {}
}

function restoreFullscreenFocus(state: FullscreenState): void {
    try {
        (state.focusBefore as HTMLElement | null)?.focus?.({
            preventScroll: true,
        });
    } catch {}
}

function decorateFullscreenVideo(state: FullscreenState, video: unknown): void {
    if (
        !isVideo(video) ||
        video === state.target ||
        state.videoAttributes.has(video) ||
        !composedContains(state.target, video)
    ) {
        return;
    }

    state.videoAttributes.set(video, attributeSnapshot(video, TARGET_ATTR));
    video.setAttribute(TARGET_ATTR, "");

    const root = video.getRootNode?.();
    if (root) ensureStyles(root);
}

export function decorateFullscreenVideos(
    state: FullscreenState,
    root: Node = state.target,
): void {
    if (state.wholeDocument) return;
    visitVideos(root, (video) => {
        forceInlinePlayback(video);
        decorateFullscreenVideo(state, video);
        return false;
    });
}

function maintainFullscreenVideos(state: FullscreenState): void {
    for (const [video, snapshot] of state.videoAttributes) {
        if (!composedContains(state.target, video)) {
            restoreAttribute(video, TARGET_ATTR, snapshot, "");
            state.videoAttributes.delete(video);
            continue;
        }
        if (video.getAttribute(TARGET_ATTR) !== "") {
            video.setAttribute(TARGET_ATTR, "");
        }
    }
}

function dispatchFullscreenChange(target: Element): void {
    const options = { bubbles: true, composed: true };

    try {
        if (target.isConnected) {
            target.dispatchEvent(new Event("fullscreenchange", options));
            target.dispatchEvent(new Event("webkitfullscreenchange", options));
        } else {
            document.dispatchEvent(new Event("fullscreenchange", options));
            document.dispatchEvent(
                new Event("webkitfullscreenchange", options),
            );
        }
    } catch {}
}

function propagateFrameEnter(state: FullscreenState): void {
    if (!hasParentFrame()) return;
    postFrameMessage(window.parent, "enter", state.frameRequestId);
}

function observeFrameNavigation(state: FullscreenState): void {
    if (!isFrameElement(state.target)) return;

    state.frameLoadListener = () => {
        if (active === state) exitViewportFullscreen();
    };
    state.target.addEventListener("load", state.frameLoadListener, true);
}

export function maintainActiveFullscreen(state: FullscreenState): void {
    if (active !== state || !state.target.isConnected) return;
    if (state.wholeDocument) return;

    const currentRoot = state.target.getRootNode?.() || document;
    if (currentRoot !== state.root) {
        state.root = currentRoot;
        ensureStyles(currentRoot);
        decorateFullscreenVideos(state);
    }
    maintainFullscreenVideos(state);

    if (!state.target.hasAttribute(TARGET_ATTR)) {
        state.target.setAttribute(TARGET_ATTR, "");
    }
    if (document.documentElement.getAttribute(ROOT_ATTR) !== state.scrollLock) {
        document.documentElement.setAttribute(ROOT_ATTR, state.scrollLock);
    }

    if (!state.popover) return;
    if (state.target.getAttribute("popover") !== "manual") {
        state.popover.attribute = attributeSnapshot(state.target, "popover");
        state.target.setAttribute("popover", "manual");
    }
    if (isPopoverOpen(state.target)) return;

    try {
        (state.target as HTMLElement).showPopover();
    } catch {}
}

function observePopoverState(state: FullscreenState): void {
    if (!state.popover) return;

    state.popoverToggleListener = () => {
        queueMicrotask(() => maintainActiveFullscreen(state));
    };
    state.target.addEventListener("toggle", state.popoverToggleListener);
}

export function enterViewportFullscreen(
    target: StyledElement,
    frameLink: FrameLink | null = null,
): boolean {
    if (!isElement(target) || !target.isConnected) return false;
    if (active?.target === target) {
        if (frameLink) {
            active.childWindow = frameLink.childWindow;
            active.frameRequestId = frameLink.frameRequestId;
            propagateFrameEnter(active);
        }
        return true;
    }
    if (active) exitViewportFullscreen();

    const wholeDocument = target === document.documentElement;
    const root = target.getRootNode?.() || document;
    const focusBefore = wholeDocument ? null : focusedElement();
    const scrollPositions = captureScrollPositions(target);
    ensureStyles(document);
    if (root !== document) ensureStyles(root);

    const targetAttribute = attributeSnapshot(target, TARGET_ATTR);
    const rootAttribute = attributeSnapshot(
        document.documentElement,
        ROOT_ATTR,
    );
    const scrollLock = wholeDocument ? "" : viewportScrollLock();
    let targetStyles: SavedStyle[] = [];
    let popover: PopoverState | null = null;

    if (!wholeDocument) {
        targetStyles = saveAndSetStyles(target, FULLSCREEN_STYLES);
        target.setAttribute(TARGET_ATTR, "");
        document.documentElement.setAttribute(ROOT_ATTR, scrollLock);
        popover = putInTopLayer(target);
    }

    const state: FullscreenState = {
        popover,
        rootAttribute,
        root,
        target,
        targetAttribute,
        targetStyles,
        videoAttributes: new Map(),
        childWindow: frameLink?.childWindow || null,
        focusBefore,
        frameLoadListener: null,
        pageKey: currentPageKey(),
        popoverToggleListener: null,
        scrollLock,
        scrollPositions,
        frameRequestId:
            frameLink?.frameRequestId ||
            (hasParentFrame() ? createFrameRequestId() : null),
        wholeDocument,
    };
    decorateFullscreenVideos(state);
    active = state;
    if (!wholeDocument) observeFullscreenStyles(state);
    observeFrameNavigation(state);
    observePopoverState(state);
    propagateFrameEnter(state);

    queueMicrotask(() => {
        if (active !== state) return;
        dispatchFullscreenChange(target);
        if (!wholeDocument) focusFullscreenPlayer(state);
    });
    return true;
}

export function exitViewportFullscreen({
    notifyChild = true,
    notifyParent = true,
}: { notifyChild?: boolean; notifyParent?: boolean } = {}): boolean {
    if (!active) return false;

    const state = active;
    active = null;
    styleObserver?.disconnect();
    styleObserver = null;
    if (state.frameLoadListener) {
        state.target.removeEventListener("load", state.frameLoadListener, true);
    }
    if (state.popoverToggleListener) {
        state.target.removeEventListener("toggle", state.popoverToggleListener);
    }

    restorePopover(state.target, state.popover);
    restoreStyles(state.target, state.targetStyles);
    restoreAttribute(state.target, TARGET_ATTR, state.targetAttribute, "");
    restoreAttribute(
        document.documentElement,
        ROOT_ATTR,
        state.rootAttribute,
        state.scrollLock,
    );
    for (const [video, snapshot] of state.videoAttributes) {
        restoreAttribute(video, TARGET_ATTR, snapshot, "");
    }

    if (notifyChild && state.childWindow) {
        postFrameMessage(state.childWindow, "exit-down", state.frameRequestId);
    }
    if (notifyParent && state.frameRequestId && hasParentFrame()) {
        postFrameMessage(window.parent, "exit-up", state.frameRequestId);
    }

    queueMicrotask(() => {
        dispatchFullscreenChange(state.target);
        if (active) return;

        restoreFullscreenFocus(state);
        if (currentPageKey() !== state.pageKey) return;
        restoreScrollPositions(state.scrollPositions);
        requestAnimationFrame(() => {
            if (!active && currentPageKey() === state.pageKey) {
                restoreScrollPositions(state.scrollPositions);
            }
        });
    });
    return true;
}
