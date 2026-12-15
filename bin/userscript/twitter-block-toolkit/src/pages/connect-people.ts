import { PRIMARY_COLUMN } from "../constants";
import type { Page } from "./types";

export const connectPeople: Page = {
    match: (path) => /^\/i\/connect_people\/?$/.test(path),
    hideBlockedRows: true,
    rows: () => document.querySelectorAll(PRIMARY_COLUMN),
};
