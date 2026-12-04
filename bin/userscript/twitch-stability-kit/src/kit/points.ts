import { CONFIG } from "./config";
import { isVisible, log } from "./env";

let lastClick = 0;

function claim(button: HTMLButtonElement, now: number): void {
    lastClick = now;
    button.click();
    log("claimed points");
}

export function claimPoints(): void {
    if (!CONFIG.autoClaimPoints) return;
    const now = Date.now();
    if (now - lastClick < CONFIG.claimCooldownMs) return;

    const icons = document.querySelectorAll(".claimable-bonus__icon");
    for (const el of icons) {
        const button = el.closest("button");
        if (button && !button.disabled && isVisible(button)) {
            claim(button, now);
            return;
        }
    }
    if (icons.length) return;

    const buttons = document.querySelectorAll<HTMLButtonElement>(
        "button[aria-label], button[data-test-selector]",
    );
    for (const button of buttons) {
        const label =
            `${button.getAttribute("aria-label") || ""} ${button.getAttribute("data-test-selector") || ""}`.toLowerCase();
        if (
            label.includes("claim") &&
            (label.includes("bonus") || label.includes("point")) &&
            !button.disabled &&
            isVisible(button)
        ) {
            claim(button, now);
            return;
        }
    }
}
