import { CONFIG } from "./config";

function restoreCleanUiElements(): void {
    document
        .querySelectorAll<HTMLElement>('[data-twitch-kit-hidden="1"]')
        .forEach((box) => {
            box.hidden = false;
            delete box.dataset.twitchKitHidden;
        });
}

export function cleanUiElements(): void {
    if (!CONFIG.cleanUi) {
        restoreCleanUiElements();
        return;
    }
    document
        .querySelectorAll<HTMLVideoElement>('[class*="carousel"] video')
        .forEach((video) => {
            try {
                if (!video.muted) video.muted = true;
                if (video.volume) video.volume = 0;
                if (!video.paused) video.pause();
            } catch {}
            const box = video.closest<HTMLElement>('[class*="carousel"]');
            if (box && !box.hidden) {
                box.dataset.twitchKitHidden = "1";
                box.hidden = true;
            }
        });

    document
        .querySelectorAll<HTMLButtonElement>("button:not([hidden])")
        .forEach((button) => {
            const label = (button.textContent || "")
                .replace(/\s+/g, " ")
                .trim();
            if (
                !/^(?:Gift Turbo|Gift a Sub|Get Ad-Free)$/i.test(label) ||
                button.hidden
            )
                return;
            button.dataset.twitchKitHidden = "1";
            button.hidden = true;
        });
}
