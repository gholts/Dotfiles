import {
    BLOCK_NOTICE,
    BLOCKED_PROFILE_SCREEN_ATTR,
    SUPPRESSED_NOTICE_ATTR,
    VIEW_POSTS_CLICKED_ATTR,
} from "./constants";
import { instance } from "./state";

export function suppressBlockNotices(): void {
    for (const cell of document.querySelectorAll(
        '[data-testid="cellInnerDiv"]',
    )) {
        const text = (cell.textContent || "").replace(/\s+/g, " ").trim();
        const isBlockNotice =
            text === BLOCK_NOTICE &&
            !cell.querySelector('article[data-testid="tweet"]');
        cell.toggleAttribute(SUPPRESSED_NOTICE_ATTR, isBlockNotice);
    }
}

function isUnblockConfirmation(dialog: Element | null | undefined): boolean {
    const confirm = dialog?.querySelector(
        '[data-testid="confirmationSheetConfirm"]',
    );
    return (confirm?.textContent || "").trim().toLowerCase() === "unblock";
}

export function cancelVisibleUnblockConfirmations(): void {
    for (const dialog of document.querySelectorAll(
        '[data-testid="confirmationSheetDialog"]',
    )) {
        if (!isUnblockConfirmation(dialog)) continue;
        dialog
            .querySelector<HTMLElement>(
                '[data-testid="confirmationSheetCancel"]',
            )
            ?.click();
    }
}

function preventUnblockConfirmClick(event: Event): void {
    const target = event.target instanceof Element ? event.target : null;
    const confirm = target?.closest('[data-testid="confirmationSheetConfirm"]');
    const dialog = confirm?.closest('[data-testid="confirmationSheetDialog"]');
    if (!dialog || !isUnblockConfirmation(dialog)) return;

    event.preventDefault();
    event.stopPropagation();
    event.stopImmediatePropagation();
    dialog
        .querySelector<HTMLElement>('[data-testid="confirmationSheetCancel"]')
        ?.click();
}

export function installUnblockGuard(): void {
    const handler = preventUnblockConfirmClick;
    instance.unblockGuardHandler = handler;
    document.addEventListener("click", handler, true);
}

export function bypassBlockedProfileScreen(): void {
    for (const emptyState of document.querySelectorAll(
        '[data-testid="emptyState"]',
    )) {
        const text = (emptyState.textContent || "").replace(/\s+/g, " ").trim();
        const button = emptyState.querySelector<HTMLElement>(
            '[data-testid="empty_state_button_text"]',
        );
        const isBlockedProfile =
            /@\w+ is blocked/i.test(text) &&
            /Viewing posts (?:won’t|won't) unblock @/i.test(text) &&
            (button?.textContent || "").trim().toLowerCase() === "view posts";

        emptyState.toggleAttribute(
            BLOCKED_PROFILE_SCREEN_ATTR,
            isBlockedProfile,
        );
        if (
            !isBlockedProfile ||
            button!.hasAttribute(VIEW_POSTS_CLICKED_ATTR)
        ) {
            continue;
        }

        button!.setAttribute(VIEW_POSTS_CLICKED_ATTR, "");
        button!.click();
    }
}
