import { POST_BUTTON_ATTR, POST_SLOT_ATTR } from "../constants";
import { ownDescendant, text, waitFor } from "../dom";
import { findPostMenu, isOwnPost } from "../native";
import { settings } from "../settings";
import { pageWindow } from "../state";
import { showToast } from "../toast";
import { setBlockIcon, stripNativeIdentity } from "./block-icon";

let postBlockQueue: Promise<unknown> = Promise.resolve();

function postHandle(article: Element): string {
    const time = ownDescendant(article, "time");
    const statusHref = time?.closest("a[href]")?.getAttribute("href") || "";
    const statusMatch = statusHref.match(/^\/?([A-Za-z0-9_]+)\/status\/\d+/);
    if (statusMatch) return statusMatch[1];

    for (const link of article.querySelectorAll('a[href^="/"]')) {
        if (link.closest("article") !== article) continue;
        const match = (link.getAttribute("href") || "").match(
            /^\/([A-Za-z0-9_]+)$/,
        );
        if (match) return match[1];
    }
    return "";
}

function caretOf(article: Element): HTMLButtonElement | undefined {
    return ownDescendant<HTMLButtonElement>(
        article,
        'button[data-testid="caret"]',
    );
}

function queuePostBlock<T>(task: () => Promise<T>): Promise<T> {
    const pending = postBlockQueue.then(task, task);
    postBlockQueue = pending.catch(() => {});
    return pending;
}

function blockMenuItem(handle: string): HTMLElement | undefined {
    const wanted = `@${handle}`.toLowerCase();
    return Array.from(
        document.querySelectorAll<HTMLElement>(
            '[data-testid="Dropdown"] [data-testid="block"]',
        ),
    ).find((item) => text(item).toLowerCase().includes(wanted));
}

function isFollowedInMenu(handle: string): boolean {
    const wanted = `unfollow @${handle}`.toLowerCase();
    return Array.from(
        document.querySelectorAll('[data-testid="Dropdown"] [role="menuitem"]'),
    ).some((item) => text(item).toLowerCase() === wanted);
}

function isBlockConfirmationFor(dialog: Element, handle: string): boolean {
    const confirm = dialog.querySelector(
        '[data-testid="confirmationSheetConfirm"]',
    );
    return (
        text(confirm).toLowerCase() === "block" &&
        text(dialog).toLowerCase().includes(`@${handle}`.toLowerCase())
    );
}

function assertNotFollowed(handle: string, followed: boolean): void {
    if (settings.protectFollowed && followed) {
        throw new Error(`You follow @${handle}. Not blocked.`);
    }
}

function blockDirectly(article: Element, handle: string): boolean {
    const caret = caretOf(article);
    const menu = caret && findPostMenu(caret);
    const author = menu?.props.tweet.user;
    if (author?.screen_name?.toLowerCase() !== handle.toLowerCase()) {
        return false;
    }
    assertNotFollowed(handle, Boolean(author.following));
    menu!._handleBlock();
    return true;
}

async function blockThroughNativeUi(
    article: Element,
    handle: string,
): Promise<void> {
    const more = caretOf(article);
    if (!more) throw new Error("Native More button unavailable.");

    let confirmation: HTMLElement | null = null;
    try {
        more.click();
        const blockItem = await waitFor(
            () => blockMenuItem(handle),
            3000,
            `Native Block action for @${handle} unavailable.`,
        );
        assertNotFollowed(handle, isFollowedInMenu(handle));
        blockItem.click();

        confirmation = await waitFor(
            () =>
                Array.from(
                    document.querySelectorAll<HTMLElement>(
                        '[data-testid="confirmationSheetDialog"]',
                    ),
                ).find((dialog) => isBlockConfirmationFor(dialog, handle)),
            3000,
            "Native block confirmation unavailable.",
        );
        const confirm = confirmation.querySelector<HTMLElement>(
            '[data-testid="confirmationSheetConfirm"]',
        );
        if (!confirm) {
            throw new Error("Native Block confirmation button unavailable.");
        }

        confirm.click();
        await waitFor(
            () => !confirmation!.isConnected,
            12000,
            "Native block request did not finish.",
        );
    } catch (error) {
        if (confirmation?.isConnected) {
            confirmation
                .querySelector<HTMLElement>(
                    '[data-testid="confirmationSheetCancel"]',
                )
                ?.click();
        } else if (document.querySelector('[data-testid="Dropdown"]')) {
            more.click();
        }
        throw error;
    }
}

function setReady(button: HTMLButtonElement, handle: string): void {
    button.dataset.state = "ready";
    button.disabled = false;
    button.setAttribute("aria-label", `Block @${handle}`);
    button.setAttribute("title", `Block @${handle}`);
}

async function onClick(
    event: Event,
    button: HTMLButtonElement,
    article: Element,
): Promise<void> {
    event.preventDefault();
    event.stopPropagation();
    event.stopImmediatePropagation();
    if (button.dataset.state !== "ready") return;

    const handle = postHandle(article) || button.dataset.handle!;
    button.dataset.state = "busy";
    button.disabled = true;
    button.setAttribute("aria-label", `Blocking @${handle}`);

    try {
        const completed =
            blockDirectly(article, handle) ||
            (await queuePostBlock(async () => {
                if (
                    !article.isConnected ||
                    !button.isConnected ||
                    postHandle(article).toLowerCase() !== handle.toLowerCase()
                ) {
                    return false;
                }
                await blockThroughNativeUi(article, handle);
                return true;
            }));
        if (!completed) {
            setReady(button, handle);
            return;
        }
        pageWindow.setTimeout(() => {
            if (button.isConnected) setReady(button, handle);
        }, 4000);
    } catch (error) {
        setReady(button, handle);
        showToast((error as Error).message || "Block failed", 6000);
    }
}

function createSlot(
    template: Element,
    article: Element,
    handle: string,
): Element | null {
    const slot = template.cloneNode(true) as Element;
    const button = slot.querySelector<HTMLButtonElement>("button");
    if (!button) return null;

    stripNativeIdentity(slot);
    slot.setAttribute(POST_SLOT_ATTR, "");
    button.setAttribute(POST_BUTTON_ATTR, "");
    button.type = "button";
    button.dataset.handle = handle;
    setReady(button, handle);
    setBlockIcon(button);
    button.addEventListener(
        "click",
        (event) => void onClick(event, button, article),
        true,
    );
    return slot;
}

export function addPostBlockButton(article: Element): void {
    const caret = caretOf(article);
    const slot = caret?.parentElement?.parentElement;
    const row = slot?.parentElement;
    if (!caret || !slot || !row) return;

    const handle = postHandle(article);
    if (!handle) return;

    const existing = ownDescendant<HTMLElement>(
        article,
        `[${POST_BUTTON_ATTR}]`,
    );
    if (existing) {
        const existingSlot = existing.closest(`[${POST_SLOT_ATTR}]`);
        if (
            existing.dataset.handle === handle &&
            existingSlot?.parentElement === row &&
            existingSlot.nextElementSibling === slot
        ) {
            return;
        }
        (existingSlot || existing).remove();
    }

    if (isOwnPost(caret)) return;
    if (getComputedStyle(row).flexDirection !== "row") return;
    const blockSlot = createSlot(slot, article, handle);
    if (blockSlot) slot.before(blockSlot);
}
