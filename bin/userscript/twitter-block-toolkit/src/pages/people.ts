import { PRIMARY_COLUMN } from "../constants";
import type { Page } from "./types";

const PATHS = [
    /^\/[A-Za-z0-9_]+\/(?:followers|following|verified_followers|followers_you_follow)\/?$/,
    /^\/[A-Za-z0-9_]+\/status\/\d+\/(?:retweets|likes)\/?$/,
];

export const people: Page = {
    match: (path) =>
        PATHS.some((pattern) => pattern.test(path)) ||
        (path === "/search" &&
            new URLSearchParams(location.search).get("f") === "user"),
    rows: () => document.querySelectorAll(PRIMARY_COLUMN),
};
