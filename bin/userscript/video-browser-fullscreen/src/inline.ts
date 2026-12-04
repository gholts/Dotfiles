import { isElement, isVideo, shadowRootOf, visitVideos } from "./dom";
import { ROOT_ATTR, TARGET_ATTR } from "./env";
import { ensureStyles, styleElements } from "./styles";
import {
    active,
    decorateFullscreenVideos,
    exitViewportFullscreen,
    maintainActiveFullscreen,
} from "./viewport";

const observedRoots = new WeakSet<Node>();

let observer: MutationObserver | null = null;

export function forceInlinePlayback(video: unknown): void {
    if (!isVideo(video)) return;
    if (!video.hasAttribute("playsinline")) {
        video.setAttribute("playsinline", "");
    }
    if (!video.hasAttribute("webkit-playsinline")) {
        video.setAttribute("webkit-playsinline", "");
    }
    try {
        if (!video.controlsList.contains("nofullscreen")) {
            video.controlsList.add("nofullscreen");
        }
    } catch {}
}

export function ensureInlinePlayback(root: Node | null | undefined): boolean {
    let found = false;

    visitVideos(root, (video) => {
        found = true;
        forceInlinePlayback(video);
        return false;
    });
    return found;
}

function observeShadowRoots(root: Node | null | undefined): void {
    if (!root) return;

    if (isElement(root)) {
        const ownShadowRoot = shadowRootOf(root);
        if (ownShadowRoot) observeRoot(ownShadowRoot);
    }

    let elements;
    try {
        elements = (root as ParentNode).querySelectorAll("*");
    } catch {
        return;
    }

    for (const element of elements) {
        const shadowRoot = shadowRootOf(element);
        if (shadowRoot) observeRoot(shadowRoot);
    }
}

export function observeRoot(root: Node | null | undefined): void {
    if (!observer || !root || observedRoots.has(root)) return;

    try {
        observer.observe(root, {
            attributeFilter: [
                ROOT_ATTR,
                TARGET_ATTR,
                "controlslist",
                "name",
                "popover",
                "playsinline",
                "slot",
                "webkit-playsinline",
            ],
            attributes: true,
            childList: true,
            subtree: true,
        });
    } catch {
        return;
    }
    observedRoots.add(root);

    if (ensureInlinePlayback(root)) ensureStyles(root);
    observeShadowRoots(root);
}

export function startObserver(): void {
    observer = new MutationObserver((records) => {
        for (const record of records) {
            const recordRoot = record.target.getRootNode?.();
            if (recordRoot && styleElements.has(recordRoot)) {
                ensureStyles(recordRoot);
            }

            if (record.type === "attributes") {
                forceInlinePlayback(record.target);
                if (active && record.attributeName === "slot") {
                    decorateFullscreenVideos(active, record.target);
                } else if (
                    active &&
                    record.attributeName === "name" &&
                    typeof HTMLSlotElement === "function" &&
                    record.target instanceof HTMLSlotElement
                ) {
                    decorateFullscreenVideos(active);
                }
                if (
                    active?.videoAttributes.has(
                        record.target as HTMLVideoElement,
                    ) &&
                    (record.target as Element).getAttribute(TARGET_ATTR) !== ""
                ) {
                    (record.target as Element).setAttribute(TARGET_ATTR, "");
                }
                continue;
            }
            for (const node of record.addedNodes) {
                if (ensureInlinePlayback(node) && recordRoot) {
                    ensureStyles(recordRoot);
                }
                observeShadowRoots(node);
                if (active) decorateFullscreenVideos(active, node);
            }
        }

        ensureStyles(document);
        if (active && !active.target.isConnected) {
            exitViewportFullscreen();
        } else if (active) {
            maintainActiveFullscreen(active);
        }
    });
}
