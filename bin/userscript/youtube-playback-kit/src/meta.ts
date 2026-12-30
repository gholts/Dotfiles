const RELEASE =
    "https://github.com/Gholts/Dotfiles/releases/download/userscript/youtube-playback-kit.user.js";

export const HEADER = `// ==UserScript==
// @name         YouTube Playback Kit
// @namespace    gholts.youtube-playback.kit
// @version      2026.12.30.3
// @description  Unlock up to 4x playback speed, the Jump ahead button and automatic best quality on YouTube.
// @author       Gholts
// @license      GNU Affero General Public License v3.0
// @homepageURL  https://github.com/Gholts/Dotfiles/tree/main/bin/userscript/youtube-playback-kit
// @updateURL    ${RELEASE}
// @downloadURL  ${RELEASE}
// @match        https://www.youtube.com/*
// @match        https://www.youtube-nocookie.com/embed/*
// @icon         https://www.google.com/s2/favicons?sz=64&domain=youtube.com
// @grant        none
// @run-at       document-start
// @inject-into  page
// ==/UserScript==

// Generated from bin/userscript/youtube-playback-kit. Edit the TypeScript sources and run \`bun run build\` in bin/userscript.
`;
