import { findHeading, findScroller, text } from "../dom";
import type { BulkSurface, Page } from "./types";

const TITLES = ["List members", "List followers"];

function dialog(): Element | null {
    return findHeading(document, TITLES)?.closest('[role="dialog"]') || null;
}

function bulk(): BulkSurface | null {
    const root = dialog();
    if (!root) return null;
    const heading = findHeading(root, TITLES);
    const header = root.querySelector('button[data-testid="app-bar-close"]')
        ?.parentElement?.parentElement;
    if (!heading || !header?.contains(heading)) return null;

    return {
        root,
        header,
        scroller: () => findScroller(root),
        noun: text(heading) === "List followers" ? "followers" : "members",
        source: "List",
        confirm:
            "Block every currently unblocked account in this X List?\n\nYou can stop the run, but completed blocks will remain.",
    };
}

export const listMembers: Page = {
    match: (path) => /^\/i\/lists\/\d+\/(?:members|followers)\/?$/.test(path),
    rows: () => {
        const root = dialog();
        return root ? [root] : [];
    },
    bulk,
};
