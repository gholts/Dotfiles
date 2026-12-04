export const CONFIG = {
    rewind: true,
    seventv: true,
    maxQuality: true,
    autoClaimPoints: true,
    autoBackToLive: true,
    autoStartWatching: true,
    cleanUi: true,
    keepPlaying: true,
    wakeLock: false,
    debug: false,
    qualityStepMs: 500,
    domCooldownMs: 250,
    claimCooldownMs: 3500,
    liveCooldownMs: 2500,
    gateCooldownMs: 3000,
    manualPauseWindowMs: 1500,
    pipKeepaliveMs: 12000,
    qualityStallWindowMs: 60000,
    qualityStallLimit: 3,
    qualitySuspendMs: 60000,
    pipMountDelayMs: 1500,
};

type Config = typeof CONFIG;
export type ToggleKey = {
    [K in keyof Config]: Config[K] extends boolean ? K : never;
}[keyof Config];

export const TOGGLES: ReadonlyArray<readonly [ToggleKey, string]> = [
    ["rewind", "Live rewind"],
    ["seventv", "7TV emotes"],
    ["maxQuality", "Max quality"],
    ["autoClaimPoints", "Claim points"],
    ["autoBackToLive", "Back to live"],
    ["autoStartWatching", "Start watching"],
    ["cleanUi", "Clean UI"],
    ["keepPlaying", "Keep playing"],
    ["wakeLock", "Wake lock"],
    ["debug", "Debug logs"],
];

const STORE_PREFIX = "twitchStabilityKit.";

function storageKey(key: string): string {
    return `${STORE_PREFIX}${key}`;
}

function readBool(key: string, fallback: boolean): boolean {
    try {
        if (typeof GM_getValue === "function") {
            const value = GM_getValue(storageKey(key), fallback);
            if (typeof value === "boolean") return value;
        }
    } catch {}
    try {
        const value = localStorage.getItem(storageKey(key));
        if (value === "true") return true;
        if (value === "false") return false;
    } catch {}
    return fallback;
}

export function writeBool(key: string, value: boolean): void {
    try {
        if (typeof GM_setValue === "function") {
            GM_setValue(storageKey(key), value);
            return;
        }
    } catch {}
    try {
        localStorage.setItem(storageKey(key), String(value));
    } catch {}
}

export function loadConfig(): void {
    for (const [key] of TOGGLES) CONFIG[key] = readBool(key, CONFIG[key]);
}
