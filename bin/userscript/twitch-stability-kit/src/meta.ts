import { VERSION } from "./version";

const RAW =
    "https://github.com/Gholts/Dotfiles/releases/download/userscript/twitch-stability-kit.user.js";

export const HEADER = `// ==UserScript==
// @name         Twitch Stability Kit
// @namespace    gholts.twitch.stability-kit
// @version      ${VERSION}
// @description  7TV emotes, ad suppression, max quality, channel points, UI cleanup, and playback keepalive for Twitch and MultiTwitch embeds.
// @author       Gholts
// @license      GNU Affero General Public License v3.0
// @homepageURL  https://github.com/Gholts/Dotfiles/tree/main/bin/userscript/twitch-stability-kit
// @updateURL    ${RAW}
// @downloadURL  ${RAW}
// @match        https://www.twitch.tv/*
// @match        https://twitch.tv/embed/*
// @match        https://player.twitch.tv/*
// @match        https://embed.twitch.tv/*
// @icon         https://assets.twitch.tv/assets/favicon-32-e29e246c157142c94346.png
// @run-at       document-start
// @inject-into  page
// @sandbox      raw
// @grant        GM_registerMenuCommand
// @grant        GM_unregisterMenuCommand
// @grant        GM_getValue
// @grant        GM_setValue
// @grant        unsafeWindow
// ==/UserScript==

// Generated from bin/userscript/twitch-stability-kit. Edit the TypeScript sources and run \`bun run build\` in bin/userscript.

// Vendored TwitchAdSolutions VAFT 37.0.0 (internal version 24).
// Source: https://github.com/pixeltris/TwitchAdSolutions/tree/f8f86706daf90daa534b26bce5b2f01238667d5f/vaft
// License: MIT
// Local fixes: worker cleanup, bounded player lookup, async playlist handling, VOD fallback.

/*
 * VOD lookup and CDN fallback adapted from:
 * https://github.com/Alban1911/TwitchRewind/tree/f06b5ba580387979370f2c777a47d2c67c594086
 * MIT License
 *
 * Copyright (c) 2026 Alban1911
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all
 * copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 * SOFTWARE.
 */
`;
