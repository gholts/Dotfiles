import { blockAccount } from "./api";
import { waitForAuth } from "./auth";
import {
    BLOCK_CONCURRENCY,
    PANEL_ID,
    REQUEST_GAP_MS,
    SCAN_BOTTOM_IDLE_MS,
    SCAN_LOADING_TIMEOUT_MS,
    SCAN_WAIT_MS,
} from "./constants";
import {
    CancelledError,
    bulk,
    cancellableDelay,
    instance,
    pageWindow,
    recentlyBlockedSuggestionIds,
} from "./state";
import { userAction } from "./suggestions";
import { showToast } from "./toast";

interface BulkSurface {
    kind: "list" | "community";
    root: Element;
    heading: Element;
    header: Element;
    listType: "members" | "followers";
    panelLabel: string;
}

function isSupportedListHeading(element: Element | null | undefined): boolean {
    const text = (element?.textContent || "").trim();
    return text === "List members" || text === "List followers";
}

function findListDialog(): Element | null {
    const headings = document.querySelectorAll(
        '#modal-header, [role="heading"], h1, h2',
    );
    for (const heading of headings) {
        if (!isSupportedListHeading(heading)) continue;
        const dialog = heading.closest('[role="dialog"]');
        if (dialog) return dialog;
    }
    return null;
}

function findCommunityMembersSurface(): BulkSurface | null {
    if (!/^\/i\/communities\/\d+\/members\/?$/.test(location.pathname)) {
        return null;
    }

    const root = document.querySelector('[data-testid="primaryColumn"]');
    if (!root) return null;

    const heading = Array.from(
        root.querySelectorAll('[role="heading"], h1, h2'),
    ).find((element) => (element.textContent || "").trim() === "Members");
    if (!heading) return null;

    let header = heading.parentElement;
    while (
        header &&
        header !== root &&
        !header.querySelector(
            'button[data-testid="app-bar-back"], button[aria-label="Back"]',
        )
    ) {
        header = header.parentElement;
    }
    if (!header || header === root) return null;

    return {
        kind: "community",
        root,
        heading,
        header,
        listType: "members",
        panelLabel: "X Community member blocker",
    };
}

function findBulkSurface(): BulkSurface | null {
    const dialog = findListDialog();
    if (dialog) {
        const heading = Array.from(
            dialog.querySelectorAll('#modal-header, [role="heading"], h1, h2'),
        ).find(isSupportedListHeading);
        const close = dialog.querySelector(
            'button[data-testid="app-bar-close"]',
        );
        const header = close?.parentElement?.parentElement;
        if (!heading || !header?.contains(heading)) return null;

        return {
            kind: "list",
            root: dialog,
            heading,
            header,
            listType:
                heading.textContent!.trim() === "List followers"
                    ? "followers"
                    : "members",
            panelLabel: "X List blocker",
        };
    }

    return findCommunityMembersSurface();
}

function updatePanel(status: string, buttonText: string): void {
    if (instance.disposed) return;
    const panel = document.getElementById(PANEL_ID);
    if (!panel) return;
    const statusElement = panel.querySelector<HTMLElement>(
        ".x-block-toolkit-status",
    );
    const button = panel.querySelector("button");
    if (statusElement) {
        statusElement.textContent = status || "";
        statusElement.hidden = !status;
    }
    if (button && buttonText) button.textContent = buttonText;
    if (button) {
        button.dataset.running = String(bulk.running);
        button.title = status || buttonText || "Block all members";
        button.setAttribute(
            "aria-label",
            status && buttonText ? `${buttonText}. ${status}` : buttonText,
        );
    }
}

export function ensureBulkPanel(): void {
    const surface = findBulkSurface();
    const existing = document.getElementById(PANEL_ID);
    if (!surface) {
        existing?.remove();
        return;
    }
    if (existing && surface.root.contains(existing)) return;
    existing?.remove();

    const panel = document.createElement("div");
    panel.id = PANEL_ID;
    panel.setAttribute("role", "region");
    panel.setAttribute("aria-label", surface.panelLabel);

    const status = document.createElement("div");
    status.className = "x-block-toolkit-status";
    status.hidden = true;
    status.setAttribute("aria-live", "polite");

    const button = document.createElement("button");
    button.type = "button";
    button.textContent = `Block all ${surface.listType}`;
    button.title =
        surface.kind === "community"
            ? "Block all members of this Community"
            : `Block all ${surface.listType} of this list`;
    button.setAttribute("aria-label", `Block all ${surface.listType}`);
    button.addEventListener("click", () => {
        if (bulk.running) {
            bulk.cancelled = true;
            updatePanel("Stopping after current request…", "Stopping…");
            return;
        }
        startBulkBlock();
    });

    panel.append(status, button);
    surface.header.appendChild(panel);
}

function findListScroller(dialog: Element): Element | null {
    const candidates = [dialog, ...dialog.querySelectorAll("*")].filter(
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

function collectVisibleMembers(
    root: Element,
    targets: Set<string>,
    alreadyBlocked: Set<string>,
): number {
    const before = targets.size + alreadyBlocked.size;

    for (const cell of root.querySelectorAll('[data-testid="UserCell"]')) {
        const action = userAction(cell);
        if (!action) continue;

        const { userId } = action;
        if (action.name === "unblock") {
            alreadyBlocked.add(userId);
            targets.delete(userId);
        } else if (!alreadyBlocked.has(userId)) {
            targets.add(userId);
        }
    }

    return targets.size + alreadyBlocked.size - before;
}

function listIsLoading(root: Element): boolean {
    return Boolean(
        root.querySelector('[role="progressbar"], [data-testid="spinner"]'),
    );
}

async function scanListMembers(
    surface: BulkSurface,
): Promise<{ targets: string[]; alreadyBlocked: number }> {
    const scroller =
        surface.kind === "community"
            ? document.scrollingElement
            : findListScroller(surface.root);
    if (!scroller) throw new Error("Member list scroller not found.");

    const targets = new Set<string>();
    const alreadyBlocked = new Set<string>();
    const initialScrollTop = scroller.scrollTop;
    let bottomWaitStartedAt = 0;

    try {
        for (let pass = 0; pass < 5000; pass++) {
            if (bulk.cancelled) throw new CancelledError();

            const foundBeforeScroll = collectVisibleMembers(
                surface.root,
                targets,
                alreadyBlocked,
            );
            updatePanel(
                `Scanning… ${targets.size} to block · ${alreadyBlocked.size} already blocked`,
                "Stop",
            );

            const oldTop = scroller.scrollTop;
            const oldHeight = scroller.scrollHeight;
            const step = Math.max(
                450,
                Math.floor(scroller.clientHeight * 0.95),
            );
            scroller.scrollTop = Math.min(oldTop + step, oldHeight);
            await cancellableDelay(SCAN_WAIT_MS);

            const foundAfterScroll = collectVisibleMembers(
                surface.root,
                targets,
                alreadyBlocked,
            );
            const atBottom =
                scroller.scrollTop + scroller.clientHeight >=
                scroller.scrollHeight - 4;
            const moved = scroller.scrollTop > oldTop + 1;
            const grew = scroller.scrollHeight > oldHeight + 1;
            const found = foundBeforeScroll + foundAfterScroll;

            if (!atBottom || moved || grew || found > 0) {
                bottomWaitStartedAt = 0;
                continue;
            }

            const now = Date.now();
            if (!bottomWaitStartedAt) bottomWaitStartedAt = now;

            const loading = listIsLoading(surface.root);
            const waitMs = now - bottomWaitStartedAt;
            if (loading) {
                updatePanel(
                    `Loading more… ${targets.size} to block · ${alreadyBlocked.size} already blocked`,
                    "Stop",
                );
            }

            if (
                (!loading && waitMs >= SCAN_BOTTOM_IDLE_MS) ||
                waitMs >= SCAN_LOADING_TIMEOUT_MS
            ) {
                break;
            }
        }
    } finally {
        if (scroller.isConnected) scroller.scrollTop = initialScrollTop;
    }

    return {
        targets: [...targets.values()],
        alreadyBlocked: alreadyBlocked.size,
    };
}

async function startBulkBlock(): Promise<void> {
    const surface = findBulkSurface();
    if (!surface) {
        showToast("Open an X List or Community members page first.");
        return;
    }
    const confirmation =
        surface.kind === "community"
            ? "Block every currently unblocked account on this Community members page?\n\nThis includes admins and moderators. You can stop the run, but completed blocks will remain."
            : "Block every currently unblocked account in this X List?\n\nYou can stop the run, but completed blocks will remain.";
    if (!pageWindow.confirm(confirmation)) {
        return;
    }

    bulk.running = true;
    bulk.cancelled = false;
    bulk.blocked = 0;
    bulk.failed = 0;
    bulk.total = 0;
    updatePanel("Waiting for X authorization…", "Stop");

    try {
        await waitForAuth(12000, true);
        const scan = await scanListMembers(surface);
        bulk.total = scan.targets.length;

        if (!bulk.total) {
            updatePanel(
                `Done. ${scan.alreadyBlocked} members already blocked.`,
                "Run again",
            );
            return;
        }

        const workerCount = Math.min(BLOCK_CONCURRENCY, bulk.total);
        let nextIndex = 0;

        const runWorker = async (workerIndex: number): Promise<void> => {
            try {
                if (workerIndex > 0) {
                    await cancellableDelay(workerIndex * REQUEST_GAP_MS);
                }

                while (!bulk.cancelled) {
                    const index = nextIndex++;
                    if (index >= bulk.total) return;
                    const userId = scan.targets[index];

                    updatePanel(
                        `Blocking ${bulk.blocked + bulk.failed}/${bulk.total}… ${workerCount} parallel`,
                        "Stop",
                    );

                    try {
                        await blockAccount(userId, {
                            cancellable: true,
                            onRateLimit: (waitMs) =>
                                updatePanel(
                                    `Rate limited. Retrying in ${Math.ceil(waitMs / 1000)}s…`,
                                    "Stop",
                                ),
                        });
                        recentlyBlockedSuggestionIds.add(userId);
                        bulk.blocked++;
                    } catch (error) {
                        if (error instanceof CancelledError) return;
                        bulk.failed++;
                        console.warn("[XBlockToolkit]", userId, error);
                    }

                    updatePanel(
                        `Blocking ${bulk.blocked + bulk.failed}/${bulk.total}… ${bulk.failed} failed`,
                        "Stop",
                    );

                    if (nextIndex < bulk.total && !bulk.cancelled) {
                        await cancellableDelay(REQUEST_GAP_MS);
                    }
                }
            } catch (error) {
                if (!(error instanceof CancelledError)) throw error;
            }
        };

        await Promise.all(
            Array.from({ length: workerCount }, (_, index) => runWorker(index)),
        );
        if (bulk.cancelled) throw new CancelledError();

        updatePanel(
            `Done. ${bulk.blocked} blocked · ${bulk.failed} failed · ${scan.alreadyBlocked} already blocked`,
            "Run again",
        );
        showToast(
            `${surface.kind === "community" ? "Community" : "List"} blocking finished: ${bulk.blocked} blocked`,
            5000,
        );
    } catch (error) {
        if (error instanceof CancelledError) {
            updatePanel(
                `Stopped. ${bulk.blocked} blocked · ${bulk.failed} failed`,
                "Resume",
            );
        } else {
            updatePanel(
                (error as Error).message || "Bulk block failed",
                "Retry",
            );
            showToast((error as Error).message || "Bulk block failed", 6000);
        }
    } finally {
        bulk.running = false;
        bulk.cancelled = false;
        const button = document.querySelector<HTMLElement>(
            `#${PANEL_ID} button`,
        );
        if (button) button.dataset.running = "false";
    }
}
