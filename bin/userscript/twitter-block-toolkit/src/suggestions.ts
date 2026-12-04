import { blockAccount } from "./api";
import {
    HIDDEN_SUGGESTION_ATTR,
    SUGGESTION_ACTIONS_ATTR,
    SUGGESTION_BLOCK_ATTR,
} from "./constants";
import { setBlockIcon } from "./posts";
import { recentlyBlockedSuggestionIds } from "./state";
import { showToast } from "./toast";

interface UserAction {
    button: HTMLButtonElement;
    userId: string;
    name: string;
}

function setSuggestionBlockIcon(button: Element): void {
    const label = button.firstElementChild || button;
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    svg.setAttribute("aria-hidden", "true");
    svg.setAttribute(
        "class",
        "r-4qtqp9 r-yyyyoo r-dnmrzs r-bnwqim r-lrvibr r-m6rgpd r-1nao33i r-16y2uox r-8kz0gk",
    );
    label.replaceChildren(svg);
    setBlockIcon(button);
}

function setSuggestionHidden(cell: Element, hidden: boolean): void {
    const row = cell.closest('[data-testid="cellInnerDiv"]') || cell;
    row.toggleAttribute(HIDDEN_SUGGESTION_ATTR, hidden);
}

function isSuggestionCell(cell: Element): boolean {
    if (location.pathname === "/i/connect_people") return true;
    if (
        /^\/i\/communities\/\d+\/members\/?$/.test(location.pathname) &&
        cell.closest('[data-testid="primaryColumn"]')
    ) {
        return true;
    }
    const complementary = cell.closest('[role="complementary"], aside');
    if (!complementary) return false;
    return Array.from(
        complementary.querySelectorAll('h1, h2, [role="heading"]'),
    ).some(
        (heading) => (heading.textContent || "").trim() === "You might like",
    );
}

function suggestionHandle(cell: Element, action: Element): string {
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

function configureSuggestionBlockButton(
    button: HTMLButtonElement,
    cell: Element,
    userId: string,
    handle: string,
): void {
    button.setAttribute(SUGGESTION_BLOCK_ATTR, "");
    button.removeAttribute("data-testid");
    button.removeAttribute("aria-describedby");
    button.removeAttribute("aria-expanded");
    button.removeAttribute("aria-haspopup");
    button.type = "button";
    button.dataset.userId = userId;
    button.dataset.state = "ready";
    button.setAttribute("aria-label", `Block @${handle}`);
    button.setAttribute("title", `Block @${handle}`);
    setSuggestionBlockIcon(button);

    for (const element of button.querySelectorAll("[id], [data-testid]")) {
        element.removeAttribute("id");
        element.removeAttribute("data-testid");
    }

    button.addEventListener(
        "click",
        async (event) => {
            event.preventDefault();
            event.stopPropagation();
            event.stopImmediatePropagation();
            if (button.dataset.state !== "ready") return;

            button.dataset.state = "busy";
            button.disabled = true;
            button.setAttribute("aria-label", `Blocking @${handle}`);

            try {
                await blockAccount(userId, {
                    onRateLimit: (waitMs) =>
                        showToast(
                            `Rate limited. Retrying in ${Math.ceil(waitMs / 1000)}s.`,
                            Math.min(waitMs, 10000),
                        ),
                });
                recentlyBlockedSuggestionIds.add(userId);
                setSuggestionHidden(cell, true);
                showToast(`Blocked @${handle}`);
            } catch (error) {
                button.dataset.state = "ready";
                button.disabled = false;
                button.setAttribute("aria-label", `Block @${handle}`);
                showToast((error as Error).message || "Block failed", 6000);
            }
        },
        true,
    );
}

export function userAction(cell: Element): UserAction | null {
    for (const button of cell.querySelectorAll<HTMLButtonElement>(
        "button[data-testid]",
    )) {
        const match = button.dataset.testid!.match(
            /^(\d+)-(follow|unfollow|unblock)$/,
        );
        if (match) return { button, userId: match[1], name: match[2] };
    }
    return null;
}

export function addSuggestionBlockButton(cell: Element): void {
    if (!isSuggestionCell(cell)) return;

    const found = userAction(cell);
    if (!found) return;
    const { button: action, userId, name: actionName } = found;
    if (!action.parentElement) return;
    const existing = cell.querySelector<HTMLElement>(
        `[${SUGGESTION_BLOCK_ATTR}]`,
    );
    const shouldHide =
        actionName === "unblock" || recentlyBlockedSuggestionIds.has(userId);
    setSuggestionHidden(cell, shouldHide);

    if (shouldHide) {
        existing?.remove();
        action.parentElement.removeAttribute(SUGGESTION_ACTIONS_ATTR);
        return;
    }

    const handle = suggestionHandle(cell, action);
    if (!handle) return;
    action.parentElement.setAttribute(SUGGESTION_ACTIONS_ATTR, "");

    const correctlyPlaced =
        existing?.dataset.userId === userId &&
        existing.parentElement === action.parentElement &&
        existing.nextElementSibling === action;
    if (correctlyPlaced) return;

    existing?.remove();
    const button = action.cloneNode(true) as HTMLButtonElement;
    configureSuggestionBlockButton(button, cell, userId, handle);
    action.before(button);
}
