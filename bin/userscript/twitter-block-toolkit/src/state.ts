import type { AuthState } from "./auth";
import { AUTH_PATCH_MARK, INSTANCE_MARK } from "./constants";
import { disposeInstance } from "./lifecycle";

interface PreviousInstance {
    recentlyBlockedSuggestionIds?: Partial<Set<string>>;
    dispose?: () => void;
}

interface Instance {
    disposed: boolean;
    observer: MutationObserver | null;
    scanFrameId: number;
    domReadyHandler: (() => void) | null;
    unblockGuardHandler: ((event: Event) => void) | null;
    recentlyBlockedSuggestionIds: Set<string>;
    dispose: () => void;
}

type PageWindow = Window &
    typeof globalThis & {
        [INSTANCE_MARK]?: PreviousInstance;
        [AUTH_PATCH_MARK]?: Partial<AuthState>;
    };

export const pageWindow: PageWindow =
    typeof unsafeWindow === "object" && unsafeWindow ? unsafeWindow : window;
export const previousInstance = pageWindow[INSTANCE_MARK];
const retainedSuggestionIds =
    previousInstance?.recentlyBlockedSuggestionIds?.add &&
    previousInstance?.recentlyBlockedSuggestionIds?.has
        ? (previousInstance.recentlyBlockedSuggestionIds as Set<string>)
        : new Set<string>();
export const instance: Instance = {
    disposed: false,
    observer: null,
    scanFrameId: 0,
    domReadyHandler: null,
    unblockGuardHandler: null,
    recentlyBlockedSuggestionIds: retainedSuggestionIds,
    dispose: disposeInstance,
};

export const bulk = {
    running: false,
    cancelled: false,
    blocked: 0,
    failed: 0,
    total: 0,
};
export const recentlyBlockedSuggestionIds =
    instance.recentlyBlockedSuggestionIds;

export class CancelledError extends Error {}

export function delay(ms: number): Promise<void> {
    return new Promise((resolve) => pageWindow.setTimeout(resolve, ms));
}

export async function cancellableDelay(ms: number): Promise<void> {
    let remaining = ms;
    while (remaining > 0) {
        if (bulk.cancelled) throw new CancelledError();
        const step = Math.min(remaining, 500);
        await delay(step);
        remaining -= step;
    }
}
