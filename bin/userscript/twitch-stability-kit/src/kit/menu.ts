import { CONFIG, TOGGLES, writeBool, type ToggleKey } from "./config";
import { cleanUiElements } from "./clean-ui";
import { injectCleanerCss } from "./css";
import { scheduleDomWork } from "./dom";
import {
    shouldPiPKeepalive,
    stopPiPKeepalive,
    updatePiPKeepalive,
} from "./playback";
import { getMainVideo } from "./player";
import { burstQuality, stopQualityBurst } from "./quality";
import { updateSevenTV } from "./seventv";
import { releaseWakeLock, requestWakeLock } from "./wake-lock";

let menuCommandIds: (string | number)[] = [];

export function registerMenuCommands(): void {
    if (typeof GM_registerMenuCommand !== "function") return;

    const unregister =
        typeof GM_unregisterMenuCommand === "function"
            ? GM_unregisterMenuCommand
            : null;
    if (menuCommandIds.length) {
        if (!unregister) return;
        for (const id of menuCommandIds) {
            try {
                unregister(id);
            } catch {}
        }
        menuCommandIds = [];
    }

    for (const [key, label] of TOGGLES) {
        const state = CONFIG[key] ? "on" : "off";
        const commandLabel = unregister
            ? `${label} = ${state}`
            : `Toggle ${label}`;
        try {
            menuCommandIds.push(
                GM_registerMenuCommand(commandLabel, () => {
                    setToggle(key, !CONFIG[key]);
                }),
            );
        } catch {}
    }
}

function setToggle(key: ToggleKey, value: boolean): void {
    CONFIG[key] = value;
    writeBool(key, value);
    applyToggleChange(key);
    registerMenuCommands();
}

function applyToggleChange(key: ToggleKey): void {
    if (key === "seventv") {
        updateSevenTV();
        return;
    }
    if (key === "maxQuality" && !CONFIG.maxQuality) stopQualityBurst();
    if (key === "wakeLock" && !CONFIG.wakeLock) releaseWakeLock();
    if (
        (key === "maxQuality" || key === "keepPlaying") &&
        !shouldPiPKeepalive()
    ) {
        stopPiPKeepalive();
    }
    if (key === "cleanUi") {
        injectCleanerCss();
        cleanUiElements();
    }

    scheduleDomWork();
    if (CONFIG.maxQuality && getMainVideo()) burstQuality(4000);
    if (CONFIG.wakeLock) requestWakeLock();
    updatePiPKeepalive();
}
