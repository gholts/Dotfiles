import { POST_BUTTON_ATTR, POST_BUTTON_WRAPPER_ATTR } from "./constants";
import { delay, pageWindow } from "./state";
import { showToast } from "./toast";

let postBlockQueue: Promise<unknown> = Promise.resolve();

function directDescendant<E extends Element = Element>(
    element: Element,
    selector: string,
): E | undefined {
    return Array.from(element.querySelectorAll<E>(selector)).find(
        (candidate) => candidate.closest("article") === element,
    );
}

function postHandle(article: Element): string {
    const time = directDescendant(article, "time");
    const statusHref = time?.closest("a[href]")?.getAttribute("href") || "";
    const statusMatch = statusHref.match(/^\/?([A-Za-z0-9_]+)\/status\/\d+/);
    if (statusMatch) return statusMatch[1];

    for (const link of article.querySelectorAll('a[href^="/"]')) {
        if (link.closest("article") !== article) continue;
        const href = link.getAttribute("href") || "";
        const match = href.match(/^\/([A-Za-z0-9_]+)$/);
        if (match) return match[1];
    }
    return "";
}

async function waitForUiElement<T>(
    find: () => T,
    timeoutMs: number,
    errorMessage: string,
): Promise<NonNullable<T>> {
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
        const element = find();
        if (element) return element;
        await delay(50);
    }
    throw new Error(errorMessage);
}

function queuePostBlock<T>(task: () => Promise<T>): Promise<T> {
    const pending = postBlockQueue.then(task, task);
    postBlockQueue = pending.catch(() => {});
    return pending;
}

function isBlockConfirmationFor(
    dialog: Element | null | undefined,
    handle: string,
): boolean {
    const confirm = dialog?.querySelector(
        '[data-testid="confirmationSheetConfirm"]',
    );
    const wanted = `@${handle}`.toLowerCase();
    return (
        (confirm?.textContent || "").trim().toLowerCase() === "block" &&
        (dialog?.textContent || "").toLowerCase().includes(wanted)
    );
}

async function blockPostThroughNativeUi(
    article: Element,
    handle: string,
): Promise<void> {
    const more = directDescendant<HTMLElement>(
        article,
        'button[data-testid="caret"]',
    );
    if (!more) throw new Error("Native More button unavailable.");

    let confirmation: HTMLElement | null = null;
    try {
        more.click();

        const blockItem = await waitForUiElement(
            () => {
                const items = Array.from(
                    document.querySelectorAll<HTMLElement>(
                        '[data-testid="Dropdown"] [data-testid="block"]',
                    ),
                );
                const wanted = `@${handle}`.toLowerCase();
                return items.find((item) =>
                    (item.textContent || "").toLowerCase().includes(wanted),
                );
            },
            3000,
            `Native Block action for @${handle} unavailable.`,
        );
        blockItem.click();

        confirmation = await waitForUiElement(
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
        if (!confirm)
            throw new Error("Native Block confirmation button unavailable.");

        confirm.click();
        await waitForUiElement(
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

function resetPostButton(button: HTMLButtonElement, handle: string): void {
    if (!button.isConnected) return;
    button.dataset.state = "ready";
    button.disabled = false;
    button.setAttribute("aria-label", `Block @${handle}`);
    button.setAttribute("title", `Block @${handle}`);
}

export function setBlockIcon(button: Element): void {
    const svg = button.querySelector("svg");
    if (!svg) return;
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.innerHTML =
        '<g><path d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20ZM4 12a8 8 0 0 1 12.9-6.31L5.69 16.9A7.96 7.96 0 0 1 4 12Zm8 8a7.96 7.96 0 0 1-4.9-1.69L18.31 7.1A8 8 0 0 1 12 20Z"></path></g>';
}

function configurePostButton(
    button: HTMLButtonElement,
    article: Element,
    handle: string,
): void {
    button.setAttribute(POST_BUTTON_ATTR, "");
    button.setAttribute("aria-label", `Block @${handle}`);
    button.setAttribute("title", `Block @${handle}`);
    button.removeAttribute("aria-describedby");
    button.removeAttribute("aria-expanded");
    button.removeAttribute("aria-haspopup");
    button.removeAttribute("data-testid");
    button.type = "button";
    button.dataset.handle = handle;
    button.dataset.state = "ready";

    for (const element of button.querySelectorAll("[id], [data-testid]")) {
        element.removeAttribute("id");
        element.removeAttribute("data-testid");
    }
    setBlockIcon(button);

    button.addEventListener(
        "click",
        async (event) => {
            event.preventDefault();
            event.stopPropagation();
            event.stopImmediatePropagation();
            if (button.dataset.state !== "ready") return;

            const currentHandle = postHandle(article) || button.dataset.handle!;
            button.dataset.state = "busy";
            button.disabled = true;
            button.setAttribute("aria-label", `Blocking @${currentHandle}`);

            try {
                const completed = await queuePostBlock(async () => {
                    const latestHandle = postHandle(article);
                    if (
                        !article.isConnected ||
                        !button.isConnected ||
                        latestHandle.toLowerCase() !==
                            currentHandle.toLowerCase()
                    ) {
                        return false;
                    }

                    await blockPostThroughNativeUi(article, currentHandle);
                    return true;
                });
                if (!completed) {
                    resetPostButton(button, currentHandle);
                    return;
                }

                pageWindow.setTimeout(() => {
                    resetPostButton(button, currentHandle);
                }, 4000);
            } catch (error) {
                resetPostButton(button, currentHandle);
                showToast((error as Error).message || "Block failed", 6000);
            }
        },
        true,
    );
}

export function addPostBlockButton(article: Element): void {
    const caret = directDescendant(article, 'button[data-testid="caret"]');
    if (!caret?.parentElement) return;

    const handle = postHandle(article);
    if (!handle) return;

    const grok = directDescendant(article, 'button[aria-label="Grok actions"]');
    if (!grok) return;

    let actionRow = grok.parentElement;
    while (actionRow && actionRow !== article && !actionRow.contains(caret)) {
        actionRow = actionRow.parentElement;
    }
    if (!actionRow || actionRow === article) return;

    let grokSlot: Element = grok;
    let caretSlot: Element = caret;
    while (grokSlot.parentElement !== actionRow) {
        grokSlot = grokSlot.parentElement!;
    }
    while (caretSlot.parentElement !== actionRow) {
        caretSlot = caretSlot.parentElement!;
    }
    if (grokSlot === caretSlot) return;

    const existing = Array.from(
        article.querySelectorAll<HTMLElement>(`[${POST_BUTTON_ATTR}]`),
    ).find((button) => button.closest("article") === article);
    if (existing) {
        const slot = existing.closest(`[${POST_BUTTON_WRAPPER_ATTR}]`);
        const correctlyPlaced =
            slot?.parentElement === actionRow &&
            slot.nextElementSibling === caretSlot;
        if (existing.dataset.handle === handle && correctlyPlaced) return;
        if (slot) slot.remove();
        else existing.remove();
    }

    const slot = grokSlot.cloneNode(true) as Element;
    const button = slot.matches("button")
        ? (slot as HTMLButtonElement)
        : slot.querySelector<HTMLButtonElement>(
              'button[aria-label="Grok actions"]',
          );
    if (!button) return;

    for (const element of [
        slot,
        ...slot.querySelectorAll("[id], [data-testid]"),
    ]) {
        element.removeAttribute("id");
        element.removeAttribute("data-testid");
    }
    slot.setAttribute(POST_BUTTON_WRAPPER_ATTR, "");
    configurePostButton(button, article, handle);
    caretSlot.before(slot);
}
