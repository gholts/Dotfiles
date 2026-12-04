import { CONFIG } from "./config";

const RUNTIME_CSS = `
  img.twitch-kit-emote {
    display: inline-block;
    height: 28px;
    max-width: none;
    vertical-align: middle;
    object-fit: contain;
  }
  .twitch-kit-emote-stack {
    display: inline-block;
    position: relative;
    height: 28px;
    vertical-align: middle;
  }
  .twitch-kit-emote-stack > .twitch-kit-emote-overlay {
    position: absolute;
    top: 0;
    left: 50%;
    transform: translateX(-50%);
  }

  .player-controls__right-control-group div:has(> #twitch-kit-pip-control) {
    display: flex !important;
    flex: 0 0 auto !important;
    flex-wrap: nowrap !important;
    white-space: nowrap !important;
  }

  #twitch-kit-pip-control {
    flex: 0 0 32px !important;
  }

  #twitch-kit-pip-control,
  #twitch-kit-pip-control * {
    animation: none !important;
    transform: none !important;
  }
`;

const CLEANER_CSS = `
  #directory-banner,
  [data-a-target="browse-banner-ad-slot"],
  [data-test-selector="sda-wrapper"],
  [data-test-selector^="channel-skins-"],
  .channel-skins-banner__interactive,
  .channel-skins-ribbon__container,
  .channel-skins-ribbon__v2-container,
  div:has(> .channel-skins-banner__interactive),
  div:has(> .channel-skins-ribbon__container),
  div[aria-label="Advertisement"],
  iframe[title="Display Ad"],
  [data-test-selector="extension-disclaimer"],
  [data-a-target="top-nav-get-bits-button"],
  [data-a-target="top-nav-get-bits-button"] ~ .tw-new-item-indicator__container,
  div:has([data-a-target="top-nav-get-bits-button"]) > .tw-new-item-indicator__container,
  [data-a-target="prime-offers-icon"],
  [data-a-target="prime-offers-icon"] ~ .tw-new-item-indicator__container,
  div:has([data-a-target="prime-offers-icon"]) > .tw-new-item-indicator__container,
  .prime-offers,
  .top-nav__prime,
  .channel-panels,
  .channel-panels-container,
  [data-test-selector="masonry_container_selector"],
  [data-test-selector="user-notice-line"],
  #twilight-sticky-footer-root,
  [style*="Channel_Promo_Banner" i],
  .channel-info-content div:has(> [style*="Channel_Promo_Banner" i]),
  .chat-room div:has(> div > button[aria-label="Previous leaderboard set" i]),
  .chat-room div:has(> div > button[aria-label$="Leaderboard" i]),
  html body [data-a-target="side-nav-stories-root"],
  html body [class*="storiesLeftNav" i],
  html body button[data-twitch-kit-hidden="1"],
  html body button[data-a-target*="gift" i],
  html body button[aria-label*="Gift a Sub" i],
  html body div:has(> div > div > button[data-a-target="gift-button"]),
  [data-target="channel-header-right"] > div:has([data-a-target="top-nav-get-bits-button"]),
  [data-a-target="video-player"] button:has([data-a-target="content-classification-warning-disclosure-overlay"]),
  [data-a-target="video-player"] .top-bar,
  [data-a-target="player-container"] .top-bar,
  .video-player .top-bar {
    display: none !important;
  }
`;

function appendStyle(id: string, css: string): void {
    const style = document.createElement("style");
    style.id = id;
    style.textContent = css;
    (document.head || document.documentElement)?.appendChild(style);
}

export function injectRuntimeCss(): void {
    if (!document.getElementById("twitch-kit-runtime-css"))
        appendStyle("twitch-kit-runtime-css", RUNTIME_CSS);
}

export function injectCleanerCss(): void {
    const existing = document.getElementById("twitch-kit-css");
    if (!CONFIG.cleanUi) {
        existing?.remove();
        return;
    }
    if (!existing) appendStyle("twitch-kit-css", CLEANER_CSS);
}
