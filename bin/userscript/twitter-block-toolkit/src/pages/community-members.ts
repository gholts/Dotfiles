import { PRIMARY_COLUMN } from "../constants";
import { findHeading } from "../dom";
import type { BulkSurface, Page } from "./types";

function bulk(): BulkSurface | null {
    const root = document.querySelector(PRIMARY_COLUMN);
    if (!root) return null;

    let header = findHeading(root, ["Members"])?.parentElement;
    while (
        header &&
        header !== root &&
        !header.querySelector(
            'button[data-testid="app-bar-back"], button[aria-label="Back"]',
        )
    ) {
        header = header.parentElement;
    }
    if (!header || header === root) return null;

    return {
        root,
        header,
        scroller: () => document.scrollingElement,
        noun: "members",
        source: "Community",
        confirm:
            "Block every currently unblocked account on this Community members page?\n\nThis includes admins and moderators. You can stop the run, but completed blocks will remain.",
    };
}

export const communityMembers: Page = {
    match: (path) => /^\/i\/communities\/\d+\/members\/?$/.test(path),
    hideBlockedRows: true,
    rows: () => document.querySelectorAll(PRIMARY_COLUMN),
    bulk,
};
