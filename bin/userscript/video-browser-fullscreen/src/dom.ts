import { FRAME_VIDEO_HINT_PATTERN, INSTANCE_KEY } from "./env";

export type FrameElement = HTMLIFrameElement | HTMLFrameElement;

export const shadowRoots = new WeakMap<Element, ShadowRoot>();

let videoSeen = false;

export function noteVideo(): void {
    videoSeen = true;
}

export function frameMayHostVideo(): boolean {
    try {
        return videoSeen || Boolean(document.querySelector("iframe, frame"));
    } catch {
        return videoSeen;
    }
}

export function isElement(value: unknown): value is Element {
    return (value && (value as Node).nodeType === Node.ELEMENT_NODE) as boolean;
}

export function isVideo(value: unknown): value is HTMLVideoElement {
    return (
        typeof HTMLVideoElement === "function" &&
        value instanceof HTMLVideoElement
    );
}

export function isFrameElement(value: unknown): value is FrameElement {
    return (
        (typeof HTMLIFrameElement === "function" &&
            value instanceof HTMLIFrameElement) ||
        (typeof HTMLFrameElement === "function" &&
            value instanceof HTMLFrameElement)
    );
}

export function isContainerNode(value: Node | null | undefined): boolean {
    const type = value?.nodeType;
    return (
        type === Node.ELEMENT_NODE ||
        type === Node.DOCUMENT_NODE ||
        type === Node.DOCUMENT_FRAGMENT_NODE
    );
}

export function shadowRootOf(element: unknown): ShadowRoot | null {
    if (!isElement(element)) return null;

    try {
        return shadowRoots.get(element) || element.shadowRoot || null;
    } catch {
        return shadowRoots.get(element) || null;
    }
}

function assignedElementsOf(element: unknown): Element[] {
    if (
        typeof HTMLSlotElement !== "function" ||
        !(element instanceof HTMLSlotElement)
    ) {
        return [];
    }

    try {
        return element.assignedElements({ flatten: true });
    } catch {
        return [];
    }
}

export function visitVideos(
    root: Node | null | undefined,
    callback: (video: HTMLVideoElement) => boolean,
    seenRoots = new Set<Node>(),
): boolean {
    return visitElements(
        root,
        (element) => isVideo(element) && callback(element),
        seenRoots,
    );
}

export function visitElements(
    root: Node | null | undefined,
    callback: (element: Element) => boolean,
    seenRoots = new Set<Node>(),
): boolean {
    if (!root || !isContainerNode(root) || seenRoots.has(root)) return false;
    seenRoots.add(root);

    if (isElement(root) && callback(root)) return true;
    for (const assigned of assignedElementsOf(root)) {
        if (visitElements(assigned, callback, seenRoots)) {
            return true;
        }
    }

    let elements;
    try {
        elements = (root as ParentNode).querySelectorAll("*");
    } catch {
        return false;
    }

    for (const element of elements) {
        if (callback(element)) return true;

        const shadowRoot = shadowRootOf(element);
        if (shadowRoot && visitElements(shadowRoot, callback, seenRoots)) {
            return true;
        }
        for (const assigned of assignedElementsOf(element)) {
            if (visitElements(assigned, callback, seenRoots)) {
                return true;
            }
        }
    }

    const ownShadowRoot = shadowRootOf(root);
    return Boolean(
        ownShadowRoot && visitElements(ownShadowRoot, callback, seenRoots),
    );
}

export function frameLooksVideoRelated(value: unknown): boolean {
    if (!isFrameElement(value)) return false;

    try {
        return Boolean(
            value.contentDocument?.querySelector("video") ||
            value.contentWindow?.[INSTANCE_KEY]?.hasVideo?.(),
        );
    } catch {}

    return FRAME_VIDEO_HINT_PATTERN.test(
        [
            value.id,
            value.getAttribute("class"),
            value.getAttribute("src"),
            value.getAttribute("title"),
        ]
            .filter(Boolean)
            .join(" "),
    );
}

export function isVideoRelated(value: unknown): boolean {
    if (!isElement(value)) return false;
    return visitElements(
        value,
        (element) => isVideo(element) || frameLooksVideoRelated(element),
    );
}

export function composedContains(container: Node, node: Node): boolean {
    let current: (Node & Partial<Slottable>) | null = node;

    while (current) {
        try {
            if (current === container || container.contains(current)) {
                return true;
            }
        } catch {}

        if (current.assignedSlot) {
            current = current.assignedSlot;
            continue;
        }
        const root = current.getRootNode?.();
        if (typeof ShadowRoot !== "function" || !(root instanceof ShadowRoot)) {
            return false;
        }
        current = root.host;
    }
    return false;
}

export function focusedElement(): Element | null {
    let element = document.activeElement;

    while (element) {
        const root = shadowRootOf(element);
        if (!root?.activeElement) break;
        element = root.activeElement;
    }
    return element;
}
