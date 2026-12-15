import { findHeading } from "../dom";
import type { Page } from "./types";

const TITLES = ["Who to follow", "You might like", "Relevant people"];

export const sidebar: Page = {
    match: () => true,
    hideBlockedRows: true,
    rows: () =>
        Array.from(document.querySelectorAll("aside")).filter(
            (aside) =>
                TITLES.includes(aside.getAttribute("aria-label") || "") ||
                findHeading(aside, TITLES),
        ),
};
