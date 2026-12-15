import { POST_ARTICLE } from "../constants";
import type { Page } from "./types";

export const timeline: Page = {
    match: () => true,
    posts: () => document.querySelectorAll(POST_ARTICLE),
};
