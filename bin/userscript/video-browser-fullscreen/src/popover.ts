import { attributeSnapshot, restoreAttribute } from "./styles";
import type { AttributeSnapshot } from "./styles";

export interface PopoverState {
    attribute: AttributeSnapshot;
    opened: boolean;
    wasOpen: boolean;
}

export function isPopoverOpen(element: Element): boolean {
    try {
        return element.matches(":popover-open");
    } catch {
        return false;
    }
}

export function putInTopLayer(target: Element): PopoverState | null {
    if (
        typeof HTMLElement !== "function" ||
        !(target instanceof HTMLElement) ||
        typeof target.showPopover !== "function"
    ) {
        return null;
    }

    const attribute = attributeSnapshot(target, "popover");
    const wasOpen = isPopoverOpen(target);
    let opened = false;

    try {
        target.setAttribute("popover", "manual");
        if (!wasOpen) {
            target.showPopover();
            opened = isPopoverOpen(target);
        }
    } catch {}

    if (!wasOpen && !opened) {
        restoreAttribute(target, "popover", attribute, "manual");
        return null;
    }
    return { attribute, opened, wasOpen };
}

export function restorePopover(
    target: Element,
    popover: PopoverState | null,
): void {
    if (!popover) return;

    try {
        if (
            popover.opened &&
            isPopoverOpen(target) &&
            target.getAttribute("popover") === "manual"
        ) {
            (target as HTMLElement).hidePopover();
        }
    } catch {}

    const restored = restoreAttribute(
        target,
        "popover",
        popover.attribute,
        "manual",
    );
    if (restored && popover.wasOpen && !isPopoverOpen(target)) {
        try {
            (target as HTMLElement).showPopover();
        } catch {}
    }
}
