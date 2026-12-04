import { flags } from "./page";
import { playerBufferState } from "./player";

interface LegacyAccessors {
    __lookupGetter__(key: string): (this: Document) => boolean;
}

function hideVisibilityChanges(): void {
    try {
        Object.defineProperty(document, "visibilityState", {
            get() {
                return "visible";
            },
        });
    } catch {}
    const hidden = (document as unknown as LegacyAccessors).__lookupGetter__(
        "hidden",
    );
    try {
        Object.defineProperty(document, "hidden", {
            get() {
                return false;
            },
        });
    } catch {}
    const block = (e: Event) => {
        e.preventDefault();
        e.stopPropagation();
        e.stopImmediatePropagation();
    };
    const visibilityChange = (e: Event) => {
        if (!hidden.call(document)) playerBufferState.hasStreamStarted = true;
        block(e);
    };
    document.addEventListener("visibilitychange", visibilityChange, true);
    document.addEventListener("webkitvisibilitychange", visibilityChange, true);
    document.addEventListener("mozvisibilitychange", visibilityChange, true);
    document.addEventListener("hasFocus", block, true);
    try {
        Object.defineProperty(
            document,
            /Firefox/.test(navigator.userAgent) ? "mozHidden" : "webkitHidden",
            {
                get() {
                    return false;
                },
            },
        );
    } catch {}
}

function preservePlayerSettings(): void {
    try {
        const keysToCache = [
            "video-quality",
            "video-muted",
            "volume",
            "lowLatencyModeEnabled",
            "persistenceEnabled",
        ];
        const cachedValues = new Map<string, string | null>();
        for (const key of keysToCache) {
            cachedValues.set(key, localStorage.getItem(key));
        }
        const realSetItem = localStorage.setItem;
        localStorage.setItem = function (key: string, value: string) {
            if (cachedValues.has(key)) {
                cachedValues.set(key, value);
            }
            realSetItem.apply(this, arguments as unknown as [string, string]);
        };
        const realGetItem = localStorage.getItem;
        localStorage.getItem = function (key: string) {
            if (cachedValues.has(key)) {
                return cachedValues.get(key)!;
            }
            return realGetItem.apply(this, arguments as unknown as [string]);
        };
        if (
            !localStorage.getItem
                .toString()
                .includes(Object.keys({ cachedValues })[0])
        ) {
            flags.localStorageHookFailed = true;
        }
    } catch (err) {
        console.log("localStorageHooks failed " + err);
        flags.localStorageHookFailed = true;
    }
}

export function onContentLoaded(): void {
    hideVisibilityChanges();
    preservePlayerSettings();
}
