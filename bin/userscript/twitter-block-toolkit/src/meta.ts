const RELEASE =
    "https://github.com/Gholts/Dotfiles/releases/download/userscript/twitter-block-toolkit.user.js";

export const HEADER = `// ==UserScript==
// @name         X Block Toolkit
// @namespace    gholts.x.block-toolkit
// @version      2026.12.15.4
// @description  Bulk-block X Lists and Communities and add native-style block controls to posts and account rows.
// @author       Gholts
// @license      GNU Affero General Public License v3.0
// @homepageURL  https://github.com/Gholts/Dotfiles/tree/main/bin/userscript/twitter-block-toolkit
// @updateURL    ${RELEASE}
// @downloadURL  ${RELEASE}
// @match        https://x.com/*
// @match        https://twitter.com/*
// @grant        unsafeWindow
// @grant        GM_getValue
// @grant        GM_setValue
// @grant        GM_registerMenuCommand
// @grant        GM_unregisterMenuCommand
// @run-at       document-start
// ==/UserScript==

// Generated from bin/userscript/twitter-block-toolkit. Edit the TypeScript sources and run \`bun run build\` in bin/userscript.
`;
