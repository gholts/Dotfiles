import { blockAccount } from "../api";
import {
    HIDDEN_ROW_ATTR,
    ROW_ACTIONS_ATTR,
    ROW_BUTTON_ATTR,
} from "../constants";
import { userAction } from "../dom";
import { blockThroughStore } from "../native";
import { settings } from "../settings";
import { recentlyBlockedIds } from "../state";
import { showToast } from "../toast";
import { setBlockIcon, stripNativeIdentity } from "./block-icon";

const LABELS = { ready: "Block", busy: "Blocking", done: "Blocked" };

function setRowHidden(cell: Element, hidden: boolean): void {
    const row = cell.closest('[data-testid="cellInnerDiv"]') || cell;
    row.toggleAttribute(HIDDEN_ROW_ATTR, hidden);
}

function rowHandle(cell: Element, action: Element): string {
    const ariaMatch = (action.getAttribute("aria-label") || "").match(
        /@([A-Za-z0-9_]+)/,
    );
    if (ariaMatch) return ariaMatch[1];

    for (const link of cell.querySelectorAll('a[href^="/"]')) {
        const match = (link.getAttribute("href") || "").match(
            /^\/([A-Za-z0-9_]+)$/,
        );
        if (match) return match[1];
    }
    return "";
}

function setState(
    button: HTMLButtonElement,
    handle: string,
    state: keyof typeof LABELS,
): void {
    button.dataset.state = state;
    button.disabled = state !== "ready";
    const label = `${LABELS[state]} @${handle}`;
    button.setAttribute("aria-label", label);
    button.setAttribute("title", label);
}

function createRowButton(
    template: HTMLButtonElement,
    cell: Element,
    userId: string,
    handle: string,
    hideBlocked: boolean,
): HTMLButtonElement {
    const button = template.cloneNode(true) as HTMLButtonElement;
    stripNativeIdentity(button);
    button.setAttribute(ROW_BUTTON_ATTR, "");
    button.type = "button";
    button.dataset.userId = userId;
    (button.firstElementChild || button).replaceChildren(
        document.createElementNS("http://www.w3.org/2000/svg", "svg"),
    );
    button.querySelector("svg")!.setAttribute("aria-hidden", "true");
    setBlockIcon(button);
    setState(button, handle, "ready");

    button.addEventListener(
        "click",
        async (event) => {
            event.preventDefault();
            event.stopPropagation();
            event.stopImmediatePropagation();
            if (button.dataset.state !== "ready") return;

            setState(button, handle, "busy");
            try {
                if (!(await blockThroughStore(cell, userId))) {
                    await blockAccount(userId, {
                        onRateLimit: (waitMs) =>
                            showToast(
                                `Rate limited. Retrying in ${Math.ceil(waitMs / 1000)}s.`,
                                Math.min(waitMs, 10000),
                            ),
                    });
                }
                recentlyBlockedIds.add(userId);
                setState(button, handle, "done");
                if (hideBlocked) setRowHidden(cell, true);
                showToast(`Blocked @${handle}`);
            } catch (error) {
                setState(button, handle, "ready");
                showToast((error as Error).message || "Block failed", 6000);
            }
        },
        true,
    );
    return button;
}

export function addRowBlockButton(cell: Element, hideBlocked: boolean): void {
    const found = userAction(cell);
    const actions = found?.button.parentElement;
    if (!found || !actions) return;

    const { button: action, userId, state } = found;
    const existing = cell.querySelector<HTMLButtonElement>(
        `[${ROW_BUTTON_ATTR}]`,
    );
    if (state === "blocked") recentlyBlockedIds.delete(userId);
    const done = recentlyBlockedIds.has(userId);
    const hidden = hideBlocked && (done || state === "blocked");
    setRowHidden(cell, hidden);

    if (
        hidden ||
        state === "blocked" ||
        (settings.protectFollowed && state === "followed")
    ) {
        existing?.remove();
        actions.removeAttribute(ROW_ACTIONS_ATTR);
        return;
    }

    const handle = rowHandle(cell, action);
    if (!handle) return;
    actions.setAttribute(ROW_ACTIONS_ATTR, "");

    let button = existing;
    if (
        !button ||
        button.dataset.userId !== userId ||
        button.parentElement !== actions ||
        button.nextElementSibling !== action
    ) {
        existing?.remove();
        button = createRowButton(action, cell, userId, handle, hideBlocked);
        action.before(button);
    }
    if (done) setState(button, handle, "done");
}
