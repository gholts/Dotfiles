import { blockAccount } from "../api";
import { waitForAuth } from "../auth";
import {
    BLOCK_CONCURRENCY,
    PANEL_ID,
    REQUEST_GAP_MS,
    SCAN_BOTTOM_IDLE_MS,
    SCAN_LOADING_TIMEOUT_MS,
    SCAN_WAIT_MS,
    USER_CELL,
} from "../constants";
import { userAction } from "../dom";
import type { BulkSurface } from "../pages/types";
import { settings } from "../settings";
import {
    CancelledError,
    bulk,
    cancellableDelay,
    instance,
    pageWindow,
    recentlyBlockedIds,
} from "../state";
import { showToast } from "../toast";

interface Collected {
    targets: Set<string>;
    alreadyBlocked: Set<string>;
    followed: Set<string>;
}

function updatePanel(status: string, buttonText: string): void {
    if (instance.disposed) return;
    const panel = document.getElementById(PANEL_ID);
    const statusElement = panel?.querySelector<HTMLElement>(
        ".x-block-toolkit-status",
    );
    const button = panel?.querySelector("button");
    if (!statusElement || !button) return;

    statusElement.textContent = status;
    statusElement.hidden = false;
    button.textContent = buttonText;
    button.dataset.running = String(bulk.running);
    button.title = status;
    button.setAttribute("aria-label", `${buttonText}. ${status}`);
}

export function syncBulkPanel(surface: BulkSurface | null): void {
    const existing = document.getElementById(PANEL_ID);
    if (existing && surface?.root.contains(existing)) return;
    existing?.remove();
    if (!surface) return;

    const panel = document.createElement("div");
    panel.id = PANEL_ID;
    panel.setAttribute("role", "region");
    panel.setAttribute("aria-label", `X ${surface.source} blocker`);

    const status = document.createElement("div");
    status.className = "x-block-toolkit-status";
    status.hidden = true;
    status.setAttribute("aria-live", "polite");

    const button = document.createElement("button");
    button.type = "button";
    button.textContent = `Block all ${surface.noun}`;
    button.title = `Block all ${surface.noun} of this ${surface.source}`;
    button.setAttribute("aria-label", `Block all ${surface.noun}`);
    button.addEventListener("click", () => {
        if (bulk.running) {
            bulk.cancelled = true;
            updatePanel("Stopping after current request…", "Stopping…");
            return;
        }
        startBulkBlock(surface);
    });

    panel.append(status, button);
    surface.header.appendChild(panel);
}

function collectVisibleMembers(root: Element, found: Collected): number {
    const size = () =>
        found.targets.size + found.alreadyBlocked.size + found.followed.size;
    const before = size();

    for (const cell of root.querySelectorAll(USER_CELL)) {
        const action = userAction(cell);
        if (!action) continue;

        const { userId } = action;
        if (action.state === "blocked") {
            found.alreadyBlocked.add(userId);
            found.targets.delete(userId);
        } else if (settings.protectFollowed && action.state === "followed") {
            found.followed.add(userId);
            found.targets.delete(userId);
        } else if (
            !found.alreadyBlocked.has(userId) &&
            !found.followed.has(userId)
        ) {
            found.targets.add(userId);
        }
    }

    return size() - before;
}

function scanStatus(prefix: string, found: Collected): string {
    const parts = [
        `${found.targets.size} to block`,
        `${found.alreadyBlocked.size} already blocked`,
    ];
    if (found.followed.size) parts.push(`${found.followed.size} followed`);
    return `${prefix} ${parts.join(" · ")}`;
}

function listIsLoading(root: Element): boolean {
    return Boolean(
        root.querySelector('[role="progressbar"], [data-testid="spinner"]'),
    );
}

async function scanMembers(surface: BulkSurface): Promise<Collected> {
    const scroller = surface.scroller();
    if (!scroller) throw new Error("Member list scroller not found.");

    const found: Collected = {
        targets: new Set(),
        alreadyBlocked: new Set(),
        followed: new Set(),
    };
    const initialScrollTop = scroller.scrollTop;
    let bottomWaitStartedAt = 0;

    try {
        for (let pass = 0; pass < 5000; pass++) {
            if (bulk.cancelled) throw new CancelledError();

            const foundBeforeScroll = collectVisibleMembers(
                surface.root,
                found,
            );
            updatePanel(scanStatus("Scanning…", found), "Stop");

            const oldTop = scroller.scrollTop;
            const oldHeight = scroller.scrollHeight;
            const step = Math.max(
                450,
                Math.floor(scroller.clientHeight * 0.95),
            );
            scroller.scrollTop = Math.min(oldTop + step, oldHeight);
            await cancellableDelay(SCAN_WAIT_MS);

            const foundAfterScroll = collectVisibleMembers(surface.root, found);
            const atBottom =
                scroller.scrollTop + scroller.clientHeight >=
                scroller.scrollHeight - 4;
            const moved = scroller.scrollTop > oldTop + 1;
            const grew = scroller.scrollHeight > oldHeight + 1;
            if (
                !atBottom ||
                moved ||
                grew ||
                foundBeforeScroll + foundAfterScroll > 0
            ) {
                bottomWaitStartedAt = 0;
                continue;
            }

            const now = Date.now();
            if (!bottomWaitStartedAt) bottomWaitStartedAt = now;

            const loading = listIsLoading(surface.root);
            const waitMs = now - bottomWaitStartedAt;
            if (loading) {
                updatePanel(scanStatus("Loading more…", found), "Stop");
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

    return found;
}

async function startBulkBlock(surface: BulkSurface): Promise<void> {
    const confirmation = settings.protectFollowed
        ? surface.confirm.replace("?", ", except accounts you follow?")
        : surface.confirm;
    if (!pageWindow.confirm(confirmation)) return;

    bulk.running = true;
    bulk.cancelled = false;
    bulk.blocked = 0;
    bulk.failed = 0;
    bulk.total = 0;
    updatePanel("Waiting for X authorization…", "Stop");

    try {
        await waitForAuth(12000, true);
        const scan = await scanMembers(surface);
        const targets = [...scan.targets];
        const skipped = `${scan.alreadyBlocked.size} already blocked${
            scan.followed.size ? ` · ${scan.followed.size} followed` : ""
        }`;
        bulk.total = targets.length;

        if (!bulk.total) {
            updatePanel(`Done. Nothing to block · ${skipped}`, "Run again");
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
                    const userId = targets[index];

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
                        recentlyBlockedIds.add(userId);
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
            `Done. ${bulk.blocked} blocked · ${bulk.failed} failed · ${skipped}`,
            "Run again",
        );
        showToast(
            `${surface.source} blocking finished: ${bulk.blocked} blocked`,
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
