import { delay } from "./state";

export interface UserAction {
    button: HTMLButtonElement;
    userId: string;
    state: "follow" | "followed" | "blocked";
}

const ACTION_STATES: Record<string, UserAction["state"]> = {
    follow: "follow",
    unfollow: "followed",
    cancel: "followed",
    unblock: "blocked",
};

export function text(element: Element | null | undefined): string {
    return (element?.textContent || "").replace(/\s+/g, " ").trim();
}

export function ownDescendant<E extends Element = Element>(
    article: Element,
    selector: string,
): E | undefined {
    return Array.from(article.querySelectorAll<E>(selector)).find(
        (candidate) => candidate.closest("article") === article,
    );
}

export function findHeading(
    root: ParentNode,
    titles: readonly string[],
): Element | undefined {
    return Array.from(
        root.querySelectorAll('#modal-header, [role="heading"], h1, h2'),
    ).find((heading) => titles.includes(text(heading)));
}

export function userAction(cell: Element): UserAction | null {
    for (const button of cell.querySelectorAll<HTMLButtonElement>(
        "button[data-testid]",
    )) {
        const match = button.dataset.testid!.match(/^(\d+)-([a-z]+)$/);
        const state = match && ACTION_STATES[match[2]];
        if (state) return { button, userId: match[1], state };
    }
    return null;
}

export function findScroller(root: Element): Element | null {
    const candidates = [root, ...root.querySelectorAll("*")].filter(
        (element) => {
            if (element.scrollHeight <= element.clientHeight + 20) return false;
            const overflow = getComputedStyle(element).overflowY;
            return overflow === "auto" || overflow === "scroll";
        },
    );
    candidates.sort(
        (a, b) =>
            b.scrollHeight - b.clientHeight - (a.scrollHeight - a.clientHeight),
    );
    return candidates[0] || null;
}

export async function waitFor<T>(
    find: () => T,
    timeoutMs: number,
    errorMessage: string,
): Promise<NonNullable<T>> {
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
        const found = find();
        if (found) return found;
        await delay(50);
    }
    throw new Error(errorMessage);
}
