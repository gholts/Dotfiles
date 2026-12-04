const RELEASE =
    "https://github.com/Gholts/Dotfiles/releases/download/userscript/video-browser-fullscreen.user.js";

export const HEADER = `// ==UserScript==
// @name         Video Browser Fullscreen Kit
// @namespace    gholts.video-browser-fullscreen.kit
// @version      2026.12.05.1
// @description  Keep macOS video fullscreen inside the browser window and preserve rapid play/pause clicks.
// @author       Gholts
// @license      GNU Affero General Public License v3.0
// @homepageURL  https://github.com/Gholts/Dotfiles/tree/main/bin/userscript/video-browser-fullscreen
// @updateURL    ${RELEASE}
// @downloadURL  ${RELEASE}
// @match        http://*/*
// @match        https://*/*
// @grant        none
// @run-at       document-start
// @inject-into  auto
// ==/UserScript==

// Generated from bin/userscript/video-browser-fullscreen. Edit the TypeScript sources and run \`bun run build\` in bin/userscript.
`;
