import { ROOT_ATTR, STYLE_ATTR, TARGET_ATTR } from "./env";

export type StyledElement = Element & ElementCSSInlineStyle;

export interface SavedStyle {
    fullscreenValue: string;
    property: string;
    priority: string;
    value: string;
    appliedPriority?: string;
    appliedValue?: string;
}

export interface AttributeSnapshot {
    existed: boolean;
    value: string | null;
}

const FULLSCREEN_CSS = `
        [${TARGET_ATTR}]::backdrop {
            background: #000 !important;
        }

        [${TARGET_ATTR}] video,
        video[${TARGET_ATTR}] {
            width: 100% !important;
            height: 100% !important;
            max-width: none !important;
            max-height: none !important;
            left: 0 !important;
            object-fit: contain !important;
            top: 0 !important;
        }

        :has(> video[${TARGET_ATTR}]) {
            width: 100% !important;
            height: 100% !important;
            max-width: none !important;
            max-height: none !important;
            min-width: 0 !important;
            min-height: 0 !important;
        }

        video[playsinline][webkit-playsinline]::-webkit-media-controls-fullscreen-button {
            display: none !important;
        }

        html[${ROOT_ATTR}~="root"],
        html[${ROOT_ATTR}~="body"] body {
            overflow: hidden !important;
        }

        html[${ROOT_ATTR}],
        html[${ROOT_ATTR}] body {
            overscroll-behavior: none !important;
            scrollbar-width: none !important;
        }
    `;

export const styleElements = new WeakMap<Node, HTMLStyleElement>();

export function ensureStyles(root: Node | null | undefined): void {
    if (!root) return;

    const existing = styleElements.get(root);
    if (
        existing &&
        (root.nodeType === Node.DOCUMENT_NODE
            ? existing.isConnected
            : existing.parentNode === root)
    ) {
        if (existing.textContent !== FULLSCREEN_CSS) {
            existing.textContent = FULLSCREEN_CSS;
        }
        return;
    }

    const style = document.createElement("style");
    style.setAttribute(STYLE_ATTR, "");
    style.textContent = FULLSCREEN_CSS;

    try {
        if (root.nodeType === Node.DOCUMENT_NODE) {
            (document.head || document.documentElement).appendChild(style);
        } else {
            root.appendChild(style);
        }
        styleElements.set(root, style);
    } catch {}
}

export function saveAndSetStyles(
    element: StyledElement,
    values: Record<string, string>,
): SavedStyle[] {
    const saved: SavedStyle[] = [];

    for (const [property, value] of Object.entries(values)) {
        const item: SavedStyle = {
            fullscreenValue: value,
            property,
            priority: element.style.getPropertyPriority(property),
            value: element.style.getPropertyValue(property),
        };
        element.style.setProperty(property, value, "important");
        item.appliedPriority = element.style.getPropertyPriority(property);
        item.appliedValue = element.style.getPropertyValue(property);
        saved.push(item);
    }

    return saved;
}

export function restoreStyles(
    element: StyledElement,
    saved: SavedStyle[],
): void {
    for (const item of saved) {
        if (
            element.style.getPropertyValue(item.property) !==
                item.appliedValue ||
            element.style.getPropertyPriority(item.property) !==
                item.appliedPriority
        ) {
            continue;
        }

        if (item.value) {
            element.style.setProperty(item.property, item.value, item.priority);
        } else {
            element.style.removeProperty(item.property);
        }
    }
}

export function attributeSnapshot(
    element: Element,
    name: string,
): AttributeSnapshot {
    return {
        existed: element.hasAttribute(name),
        value: element.getAttribute(name),
    };
}

export function restoreAttribute(
    element: Element,
    name: string,
    snapshot: AttributeSnapshot,
    expectedValue: string,
): boolean {
    if (element.getAttribute(name) !== expectedValue) return false;

    if (snapshot.existed) {
        element.setAttribute(name, snapshot.value ?? "");
    } else {
        element.removeAttribute(name);
    }
    return true;
}
