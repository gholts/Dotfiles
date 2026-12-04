import { CONFIG } from "./config";
import { log } from "./env";
import {
    findPlayer,
    getMainVideo,
    getPlayerRoot,
    type Quality,
} from "./player";

type QualityLike = Quality | string | null | undefined;

const qualityLabel = (q: QualityLike): string => {
    const o = q as Quality | undefined;
    return String(o?.group || o?.name || o?.quality || q || "");
};

const qualityParts = (q: QualityLike): string[] => {
    const o = q as Quality | undefined;
    return [
        o?.group,
        o?.name,
        o?.quality,
        o?.label,
        o?.displayName,
        typeof q === "string" ? q : null,
    ]
        .filter(Boolean)
        .map(String);
};

const qualityHeight = (q: Quality): number => {
    const label = qualityLabel(q).toLowerCase();
    const parsed = label.match(/(\d{3,4})p/);
    if (Number(q?.height)) return Number(q.height);
    if (parsed) return Number(parsed[1]);
    if (label === "source" || label === "chunked") return 10000;
    return 0;
};

const qualityFps = (q: Quality): number => {
    const parsed = qualityLabel(q).match(/p(\d{2,3})/);
    return Number(q?.frameRate || q?.framerate || (parsed && parsed[1]) || 0);
};

const isAutoQuality = (q: Quality): boolean =>
    qualityParts(q).some((part) => part.toLowerCase().includes("auto"));

let qualityTimer = 0;
let qualityUntil = 0;
let qualityOk = 0;
let qualitySuspendedUntil = 0;
const qualityStalls: number[] = [];

function qualityBlocked(): boolean {
    return Date.now() < qualitySuspendedUntil;
}

export function forceBestQuality(): boolean {
    if (!CONFIG.maxQuality || qualityBlocked()) return false;
    try {
        const player = findPlayer();
        if (!player) return false;
        const best = player
            .getQualities()
            .filter(
                (quality) =>
                    !isAutoQuality(quality) && qualityHeight(quality) > 0,
            )
            .sort(
                (a, b) =>
                    qualityHeight(b) - qualityHeight(a) ||
                    qualityFps(b) - qualityFps(a),
            )[0];
        if (!best) return false;

        const bestParts = qualityParts(best);
        const currentIsBest = qualityParts(player.getQuality?.()).some((part) =>
            bestParts.includes(part),
        );
        if (player.isAutoQualityMode?.()) player.setAutoQualityMode(false);
        if (currentIsBest) return true;
        player.setQuality(best, false);
        log("quality", qualityLabel(best));
    } catch (err) {
        log("quality error", err);
    }
    return false;
}

export function recordQualityStall(): void {
    const video = getMainVideo();
    if (!CONFIG.maxQuality || !video || video.seeking || video.paused) return;
    const now = Date.now();
    while (
        qualityStalls.length &&
        now - qualityStalls[0] > CONFIG.qualityStallWindowMs
    ) {
        qualityStalls.shift();
    }
    qualityStalls.push(now);
    if (qualityStalls.length >= CONFIG.qualityStallLimit) {
        qualitySuspendedUntil = now + CONFIG.qualitySuspendMs;
        stopQualityBurst();
        qualityStalls.length = 0;
        findPlayer()?.setAutoQualityMode?.(true);
        log("quality suspended");
    }
}

export function burstQuality(durationMs: number): void {
    if (!CONFIG.maxQuality || qualityBlocked() || !getPlayerRoot()) return;
    qualityUntil = Math.max(qualityUntil, Date.now() + durationMs);
    qualityOk = 0;
    if (qualityTimer) return;

    const tick = () => {
        qualityTimer = 0;
        const ok = forceBestQuality();
        if (ok && ++qualityOk >= 2) return;
        if (Date.now() <= qualityUntil)
            qualityTimer = window.setTimeout(tick, CONFIG.qualityStepMs);
    };

    qualityTimer = window.setTimeout(tick, 0);
}

export function stopQualityBurst(): void {
    if (qualityTimer) window.clearTimeout(qualityTimer);
    qualityTimer = 0;
    qualityUntil = 0;
    qualityOk = 0;
}
