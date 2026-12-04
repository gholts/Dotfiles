import { CONFIG } from "./config";
import { isDocumentHidden } from "./env";
import { getNativeMainVideo, nativePiPActive, updatePiPButton } from "./pip";
import { getMainVideo } from "./player";
import { burstQuality, forceBestQuality, recordQualityStall } from "./quality";
import { finishSeek, updateRewind } from "./rewind";
import { releaseWakeLock, requestWakeLock } from "./wake-lock";

const boundVideos = new WeakSet<HTMLVideoElement>();
let wasPlaying = false;
let lastPlayerInputAt = 0;
let lastManualPauseAt = 0;
let pipKeepaliveTimer = 0;
let playbackRecoveryTimer = 0;

export function notePlayerInput(): void {
    lastPlayerInputAt = Date.now();
}

export function noteDocumentHidden(): void {
    const video = getMainVideo();
    const activeVideo = !!video && !video.paused && !video.ended;
    wasPlaying =
        Date.now() - lastManualPauseAt < CONFIG.manualPauseWindowMs
            ? false
            : wasPlaying || activeVideo;
}

function isManagedVideo(video: HTMLVideoElement): boolean {
    return video?.isConnected && video === getMainVideo();
}

function isPiPVideo(video: HTMLVideoElement | null): boolean {
    return !!video && nativePiPActive(getNativeMainVideo());
}

export function stopPiPKeepalive(): void {
    if (pipKeepaliveTimer) window.clearInterval(pipKeepaliveTimer);
    pipKeepaliveTimer = 0;
}

export function shouldPiPKeepalive(): boolean {
    const video = getMainVideo();
    return (
        !!video &&
        isPiPVideo(video) &&
        (CONFIG.maxQuality || CONFIG.keepPlaying)
    );
}

function runPiPKeepalive(): void {
    const video = getMainVideo();
    if (!video || !isPiPVideo(video)) return;
    if (CONFIG.maxQuality) forceBestQuality();
    if (CONFIG.keepPlaying && wasPlaying && video.paused && !video.ended)
        resumeVideo();
}

export function updatePiPKeepalive(): void {
    if (!shouldPiPKeepalive()) {
        stopPiPKeepalive();
        return;
    }
    if (!pipKeepaliveTimer) {
        runPiPKeepalive();
        pipKeepaliveTimer = window.setInterval(() => {
            if (shouldPiPKeepalive()) runPiPKeepalive();
            else stopPiPKeepalive();
        }, CONFIG.pipKeepaliveMs);
    }
}

function recoverPlaybackSoon(delayMs = 1000): void {
    const video = getMainVideo();
    if (
        !CONFIG.keepPlaying ||
        !wasPlaying ||
        !isPiPVideo(video) ||
        playbackRecoveryTimer
    )
        return;
    playbackRecoveryTimer = window.setTimeout(() => {
        playbackRecoveryTimer = 0;
        if (
            !CONFIG.keepPlaying ||
            !wasPlaying ||
            video !== getMainVideo() ||
            !isPiPVideo(video)
        )
            return;
        resumeVideo();
        if (CONFIG.maxQuality) forceBestQuality();
    }, delayMs);
}

function bindVideo(video: HTMLVideoElement | null): void {
    if (!video || boundVideos.has(video)) return;
    boundVideos.add(video);
    wasPlaying = !video.paused && !video.ended;
    for (const name of ["play", "playing"]) {
        video.addEventListener(
            name,
            () => {
                if (!isManagedVideo(video)) return;
                finishSeek(video);
                wasPlaying = true;
                updateRewind();
                burstQuality(6000);
                updatePiPKeepalive();
                requestWakeLock();
            },
            true,
        );
    }
    video.addEventListener("seeked", () => {
        if (isManagedVideo(video)) finishSeek(video);
    });
    video.addEventListener(
        "pause",
        () => {
            if (!isManagedVideo(video)) return;
            releaseWakeLock();
            const now = Date.now();
            if (
                !isDocumentHidden() ||
                isPiPVideo(video) ||
                now - lastPlayerInputAt < CONFIG.manualPauseWindowMs
            ) {
                wasPlaying = false;
                lastManualPauseAt = now;
            } else {
                recoverPlaybackSoon();
            }
        },
        true,
    );
    video.addEventListener(
        "enterpictureinpicture",
        () => {
            if (!isManagedVideo(video)) return;
            wasPlaying = !video.paused && !video.ended;
            burstQuality(15000);
            updatePiPKeepalive();
            updatePiPButton();
        },
        true,
    );
    video.addEventListener(
        "leavepictureinpicture",
        () => {
            stopPiPKeepalive();
            updatePiPButton();
        },
        true,
    );
    video.addEventListener(
        "webkitpresentationmodechanged",
        () => {
            updatePiPKeepalive();
            updatePiPButton();
        },
        true,
    );
    for (const name of ["waiting", "stalled"]) {
        video.addEventListener(
            name,
            () => {
                if (!isManagedVideo(video)) return;
                recordQualityStall();
                recoverPlaybackSoon(1500);
            },
            true,
        );
    }
    video.addEventListener(
        "suspend",
        () => {
            if (isManagedVideo(video)) recoverPlaybackSoon(1500);
        },
        true,
    );
    video.addEventListener(
        "loadedmetadata",
        () => {
            if (isManagedVideo(video)) {
                updateRewind();
                burstQuality(8000);
            }
        },
        true,
    );
    video.addEventListener(
        "canplay",
        () => {
            if (isManagedVideo(video)) burstQuality(5000);
        },
        true,
    );
}

export function bindVideos(): void {
    bindVideo(getMainVideo());
    updatePiPKeepalive();
}

export function resumeVideo(): void {
    if (!CONFIG.keepPlaying || !wasPlaying) return;
    const video = getMainVideo();
    try {
        if (
            video?.paused &&
            boundVideos.has(video) &&
            !video.ended &&
            (video.readyState >= 2 || isPiPVideo(video))
        ) {
            video.play().catch(() => {});
        }
    } catch {}
}
