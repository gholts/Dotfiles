import { isAd, mainPlayer, type Player } from "./player";

const MODEL_PATH =
    "playerOverlays.playerOverlayRenderer.playerOverlayLayerRenderers.playerOverlayLayerRenderer.featurePlayerOverlayRenderers.featurePlayerOverlayRenderer.content.elementRenderer.newElement.type.componentType.model.timelyActionsOverlayModel";
const ICON_PATH =
    "M4.382 5.733C3.391 5.012 2 5.72 2 6.946v10.109c0 1.226 1.39 1.934 2.382 1.213L12 12.728v4.327c0 1.226 1.39 1.934 2.382 1.213L23 12l-8.618-6.267C13.391 5.012 12 5.72 12 6.946v4.327l-7.618-5.54Z";
const MIN_SEEK = 3;
const MAX_SEEK = 60;
const IS_MAC = /Mac/.test(navigator.platform);

type TimelyAction = {
    buttonData?: { title?: string };
    cueRange?: {
        startTimeMilliseconds?: string;
        endTimeMilliseconds?: string;
    };
    smartSkipMetadata?: unknown;
    maxVisibleDurationMs?: string;
    seekToTimeMs?: string;
};
type Skip = {
    title: string;
    start: number;
    end: number;
    target: number;
    visibleMs: number;
};

let videoId: string | undefined;
let skips: Skip[] = [];
let position = 0;
let rate = 1;
let active: Skip | undefined;
let hideTimer: number | undefined;
let button: HTMLButtonElement | undefined;
let label: HTMLSpanElement | undefined;
let marker: HTMLDivElement | undefined;

function findActions(value: unknown): TimelyAction[] {
    if (!value || typeof value !== "object") return [];
    const actions = (value as { primaryTimelyActions?: TimelyAction[] })
        .primaryTimelyActions;
    if (Array.isArray(actions)) return actions;
    return Object.values(value).flatMap(findActions);
}

function toSkip(action: TimelyAction): Skip[] {
    const start = Number(action.cueRange?.startTimeMilliseconds) / 1000;
    const end = Number(action.cueRange?.endTimeMilliseconds) / 1000;
    const target = Number(action.seekToTimeMs) / 1000;
    if (!action.smartSkipMetadata || !(start < end) || !(target > start))
        return [];
    return [
        {
            title: action.buttonData?.title || "Jump ahead",
            start,
            end,
            target,
            visibleMs: Number(action.maxVisibleDurationMs) || 8000,
        },
    ];
}

async function fetchSkips(id: string) {
    const response = await fetch("/youtubei/v1/next?prettyPrint=false", {
        method: "POST",
        credentials: "omit",
        headers: {
            "Content-Type": "application/json",
            "X-Goog-FieldMask": MODEL_PATH,
        },
        body: JSON.stringify({
            context: {
                client: {
                    clientName: "IOS",
                    clientVersion: "21.41.5",
                    hl: document.documentElement.lang || "en",
                },
            },
            videoId: id,
        }),
    });
    return response.ok
        ? findActions(await response.json()).flatMap(toSkip)
        : [];
}

function hide() {
    clearTimeout(hideTimer);
    active = undefined;
    button?.classList.remove("ypk-visible");
    marker?.classList.remove("ypk-visible");
}

function jump() {
    if (!active) return;
    const { target, title } = active;
    const player = document.querySelector<Player>("#movie_player");
    hide();
    if (player?.seekToTimeWithAnimation)
        player.seekToTimeWithAnimation(target * 1000, title);
    else player?.seekTo?.(target, true);
}

function createControls() {
    const style = document.createElement("style");
    style.textContent = `
.ypk-jump-ahead {
    position: relative;
    display: none;
    align-items: center;
    height: 36px;
    padding: 0 10px 0 16px;
    border: 0;
    border-radius: 18px;
    background: var(--yt-sys-color-baseline--overlay-background-medium, rgba(0, 0, 0, 0.6));
    -webkit-backdrop-filter: var(--yt-frosted-glass-backdrop-filter-override, blur(16px));
    backdrop-filter: var(--yt-frosted-glass-backdrop-filter-override, blur(16px));
    color: #fff;
    font: 500 14px/36px "YouTube Noto", Roboto, Arial, sans-serif;
    white-space: nowrap;
    cursor: pointer;
    opacity: 0;
    transition: opacity 0.25s cubic-bezier(0, 0, 0.2, 1), display 0.25s allow-discrete;
}
.ypk-jump-ahead::after {
    content: "";
    position: absolute;
    inset: 0;
    border-radius: inherit;
}
.ypk-jump-ahead:hover::after {
    background: var(--yt-sys-color-baseline--overlay-button-secondary, rgba(255, 255, 255, 0.1));
}
.ypk-jump-ahead svg {
    width: 24px;
    height: 24px;
    margin-left: 6px;
    fill: currentColor;
}
.ypk-jump-ahead.ypk-visible {
    display: flex;
    opacity: 1;
}
@starting-style {
    .ypk-jump-ahead.ypk-visible {
        opacity: 0;
    }
}
.ad-showing .ypk-jump-ahead,
.ytp-settings-shown .ypk-jump-ahead,
.ytp-player-minimized .ypk-jump-ahead {
    display: none;
}
.ypk-jump-marker {
    position: absolute;
    top: 50%;
    z-index: 42;
    width: 8px;
    height: 8px;
    margin: -4px 0 0 -4px;
    border-radius: 50%;
    background: #fff;
    box-shadow: 0 0 2px rgba(0, 0, 0, 0.6);
    pointer-events: none;
    opacity: 0;
    transform: scale(0);
    transition: opacity 0.2s cubic-bezier(0.05, 0, 0, 1), transform 0.2s cubic-bezier(0.05, 0, 0, 1);
}
.ypk-jump-marker.ypk-visible {
    opacity: 1;
    transform: none;
}
.ytp-progress-bar-container:hover .ypk-jump-marker.ypk-visible {
    transform: scale(1.25);
}`;
    document.head.append(style);

    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("aria-hidden", "true");
    const path = document.createElementNS(svg.namespaceURI, "path");
    path.setAttribute("d", ICON_PATH);
    svg.append(path);

    label = document.createElement("span");
    button = document.createElement("button");
    button.type = "button";
    button.className = "ypk-jump-ahead";
    button.append(label, svg);
    button.addEventListener("click", (event) => {
        event.stopPropagation();
        button?.blur();
        jump();
    });
    button.addEventListener("dblclick", (event) => event.stopPropagation());

    marker = document.createElement("div");
    marker.className = "ypk-jump-marker";
}

function offer(player: Player, time: number) {
    if (isAd(player)) return;
    const skip = skips.find(({ start, end }) => time >= start && time < end);
    if (!skip) return hide();
    if (!button) createControls();
    const slot = player.querySelector(".ytp-timely-actions-content");
    if (!slot) return;
    if (button!.parentElement !== slot) slot.append(button!);
    label!.textContent = skip.title;
    button!.classList.add("ypk-visible");

    const bar = player.querySelector(".ytp-progress-bar");
    const duration = player.getDuration?.();
    if (bar && duration) {
        if (marker!.parentElement !== bar) bar.append(marker!);
        marker!.style.left = `${(skip.target / duration) * 100}%`;
        marker!.classList.add("ypk-visible");
    }

    active = skip;
    clearTimeout(hideTimer);
    hideTimer = window.setTimeout(hide, skip.visibleMs);
}

function onLoaded(event: Event) {
    const found = mainPlayer(event);
    if (!found) return;
    position = found.video.currentTime;
    rate = found.video.playbackRate;
    const id = found.player.getVideoData?.()?.video_id;
    if (!id || id === videoId) return;
    videoId = id;
    skips = [];
    hide();
    fetchSkips(id).then(
        (result) => {
            if (videoId === id) skips = result;
        },
        () => {
            if (videoId === id) videoId = undefined;
        },
    );
}

function onTimeUpdate(event: Event) {
    const found = mainPlayer(event);
    if (!found || found.video.seeking) return;
    position = found.video.currentTime;
    if (active && (position < active.start || position >= active.end)) hide();
}

function onSeeking(event: Event) {
    const found = mainPlayer(event);
    if (!found) return;
    const time = found.video.currentTime;
    const distance = time - position;
    position = time;
    if (distance >= MIN_SEEK && distance <= MAX_SEEK) offer(found.player, time);
    else hide();
}

function onRateChange(event: Event) {
    const found = mainPlayer(event);
    if (!found) return;
    const next = found.video.playbackRate;
    if (next > rate && next >= 2 && !found.video.paused)
        offer(found.player, found.video.currentTime);
    rate = next;
}

function onKeyDown(event: KeyboardEvent) {
    if (
        !active ||
        event.key !== "ArrowRight" ||
        !(IS_MAC ? event.altKey : event.ctrlKey)
    )
        return;
    const target = event.target as HTMLElement;
    if (target.isContentEditable || /^(INPUT|TEXTAREA)$/.test(target.tagName))
        return;
    event.preventDefault();
    event.stopImmediatePropagation();
    jump();
}

export function installJumpAhead() {
    document.addEventListener("loadeddata", onLoaded, true);
    document.addEventListener("timeupdate", onTimeUpdate, true);
    document.addEventListener("seeking", onSeeking, true);
    document.addEventListener("ratechange", onRateChange, true);
    window.addEventListener("keydown", onKeyDown, true);
}
