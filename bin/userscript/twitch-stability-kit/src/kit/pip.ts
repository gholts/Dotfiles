import { CONFIG } from "./config";
import { log, pageGlobal } from "./env";
import { PLAYER_ROOT_SELECTOR, getMainVideo, getPlayerRoot } from "./player";

interface WebKitVideo extends HTMLVideoElement {
    webkitPresentationMode?: string;
    webkitSetPresentationMode?(mode: string): void;
    webkitSupportsPresentationMode?(mode: string): boolean;
}

let pipButton: HTMLButtonElement | null = null;
let pipMountTemplate: Element | null = null;
let pipMountTemplateAt = 0;
let pipMountTimer = 0;

export function getNativeMainVideo(): WebKitVideo | null {
    try {
        const nativeRoot =
            pageGlobal.document?.querySelector(PLAYER_ROOT_SELECTOR);
        const nativeVideo = nativeRoot?.querySelector("video");
        if (nativeVideo) return nativeVideo;
    } catch {}
    return getMainVideo();
}

function nativePiPSupport(video: WebKitVideo | null) {
    let standardRequest: HTMLVideoElement["requestPictureInPicture"] | null =
        null;
    try {
        const candidate =
            video?.requestPictureInPicture ||
            pageGlobal.HTMLVideoElement?.prototype?.requestPictureInPicture;
        if (typeof candidate === "function") standardRequest = candidate;
    } catch {}
    return {
        standardRequest,
        webkit: typeof video?.webkitSetPresentationMode === "function",
    };
}

export function nativePiPActive(video: WebKitVideo | null): boolean {
    if (!video) return false;
    try {
        const nativeDocument = video.ownerDocument || pageGlobal.document;
        if (nativeDocument?.pictureInPictureElement === video) return true;
    } catch {}
    return video.webkitPresentationMode === "picture-in-picture";
}

export function updatePiPButton(): void {
    if (!pipButton?.isConnected) return;
    const video = getNativeMainVideo();
    const support = nativePiPSupport(video);
    const supported = !!(support.standardRequest || support.webkit);
    const active = nativePiPActive(video);
    pipButton.disabled = !video || !supported;
    pipButton.setAttribute("aria-pressed", String(active));
    pipButton.setAttribute(
        "aria-label",
        active ? "Exit system mini player" : "Open system mini player",
    );
    pipButton.title = pipButton.disabled
        ? "System mini player unavailable"
        : pipButton.getAttribute("aria-label")!;
}

async function toggleNativePiP(): Promise<void> {
    const video = getNativeMainVideo();
    if (!video) return;
    const nativeDocument = video.ownerDocument || pageGlobal.document;
    const support = nativePiPSupport(video);
    try {
        if (nativeDocument?.pictureInPictureElement) {
            await nativeDocument.exitPictureInPicture?.();
        } else if (nativePiPActive(video) && support.webkit) {
            video.webkitSetPresentationMode!("inline");
        } else if (support.standardRequest) {
            await support.standardRequest.call(video);
        } else if (support.webkit) {
            if (
                typeof video.webkitSupportsPresentationMode !== "function" ||
                video.webkitSupportsPresentationMode("picture-in-picture")
            ) {
                video.webkitSetPresentationMode!("picture-in-picture");
            }
        }
    } catch (err) {
        log("mini player error", err);
    }
    updatePiPButton();
}

function schedulePiPButtonMount(delayMs: number): void {
    if (pipMountTimer) return;
    pipMountTimer = window.setTimeout(
        () => {
            pipMountTimer = 0;
            ensurePiPButton();
        },
        Math.max(50, delayMs),
    );
}

function playerControlsHavePiPRoom(settingsButton: Element): boolean {
    const group = settingsButton.closest(
        ".player-controls__right-control-group",
    );
    if (!group) return false;
    const available = group.getBoundingClientRect().width;
    const used = [...group.children].reduce(
        (width, child) => width + child.getBoundingClientRect().width,
        0,
    );
    return available >= used + 32;
}

export function ensurePiPButton(): void {
    const existing = document.getElementById("twitch-kit-pip-control");
    if (existing?.isConnected) {
        pipButton = existing.querySelector("button");
        updatePiPButton();
        return;
    }

    const root = getPlayerRoot();
    const settingsButton = root?.querySelector(
        '[data-a-target="player-settings-button"]',
    );
    const template = settingsButton?.closest('[class*="InjectLayout"]');
    if (!settingsButton || !template?.parentElement) return;

    const now = Date.now();
    if (pipMountTemplate !== template) {
        pipMountTemplate = template;
        pipMountTemplateAt = now;
    }
    const mountDelay = CONFIG.pipMountDelayMs - (now - pipMountTemplateAt);
    if (mountDelay > 0) {
        schedulePiPButtonMount(mountDelay);
        return;
    }
    if (!playerControlsHavePiPRoom(settingsButton)) {
        return;
    }

    const control = template.cloneNode(true) as Element;
    control.id = "twitch-kit-pip-control";
    control.querySelectorAll("[id]").forEach((element) => {
        element.removeAttribute("id");
    });
    const button = control.querySelector("button");
    const svg = button?.querySelector("svg");
    if (!button || !svg) return;

    button.removeAttribute("aria-expanded");
    button.removeAttribute("aria-haspopup");
    button.removeAttribute("data-a-target");
    button.dataset.twitchKitPipButton = "1";
    button.type = "button";
    svg.replaceChildren();
    const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
    path.setAttribute(
        "d",
        "M3 4h18a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-8v-2h8V6H3v12h7v2H3a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Zm10 7h7v6h-7v-6Z",
    );
    svg.appendChild(path);
    button.addEventListener("click", (event) => {
        event.preventDefault();
        event.stopPropagation();
        toggleNativePiP();
    });

    template.parentElement.insertBefore(control, template);
    pipButton = button;
    updatePiPButton();
}
