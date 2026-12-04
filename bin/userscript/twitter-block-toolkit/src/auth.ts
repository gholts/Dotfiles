import { AUTH_PATCH_MARK } from "./constants";
import { CancelledError, bulk, delay, pageWindow } from "./state";

export interface AuthState {
    kind: "x-block-toolkit-auth";
    bearerToken: string;
    nativeFetch: typeof fetch | null;
}

export let authState: AuthState | null = null;

function getHeader(headers: any, name: string): unknown {
    if (!headers) return "";
    const wanted = name.toLowerCase();

    try {
        if (typeof headers.get === "function") {
            return headers.get(name) || "";
        }
    } catch {}

    if (Array.isArray(headers)) {
        for (const [key, value] of headers) {
            if (String(key).toLowerCase() === wanted) return value;
        }
        return "";
    }

    if (typeof headers === "object") {
        for (const key of Object.keys(headers)) {
            if (key.toLowerCase() === wanted) return headers[key];
        }
    }

    return "";
}

function captureBearer(state: AuthState, value: unknown): void {
    const token = String(value || "").trim();
    if (/^Bearer\s+\S+/i.test(token)) state.bearerToken = token;
}

function captureFetchHeaders(
    state: AuthState,
    input: RequestInfo | URL,
    init: RequestInit | undefined,
): void {
    try {
        captureBearer(state, getHeader(init?.headers, "authorization"));
        captureBearer(
            state,
            getHeader((input as Request | undefined)?.headers, "authorization"),
        );
    } catch {}
}

export function patchAuthHeaders(): void {
    const shared = pageWindow[AUTH_PATCH_MARK];
    if (
        shared &&
        typeof shared === "object" &&
        shared.kind === "x-block-toolkit-auth" &&
        typeof shared.nativeFetch === "function"
    ) {
        authState = shared as AuthState;
        return;
    }

    const currentFetch = pageWindow.fetch;
    authState = {
        kind: "x-block-toolkit-auth",
        bearerToken: "",
        nativeFetch:
            typeof currentFetch === "function"
                ? currentFetch.bind(pageWindow)
                : null,
    };
    pageWindow[AUTH_PATCH_MARK] = authState;

    if (typeof currentFetch === "function") {
        pageWindow.fetch = function (
            this: unknown,
            input: RequestInfo | URL,
            init?: RequestInit,
        ) {
            captureFetchHeaders(authState!, input, init);
            return currentFetch.apply(
                this,
                arguments as unknown as Parameters<typeof fetch>,
            );
        };
    }

    const Xhr = pageWindow.XMLHttpRequest;
    const originalSetHeader = Xhr?.prototype?.setRequestHeader;
    if (typeof originalSetHeader === "function") {
        Xhr.prototype.setRequestHeader = function (
            this: XMLHttpRequest,
            name: string,
            value: string,
        ) {
            if (String(name || "").toLowerCase() === "authorization") {
                captureBearer(authState!, value);
            }
            return originalSetHeader.apply(
                this,
                arguments as unknown as [string, string],
            );
        };
    }
}

export function getCsrfToken(): string {
    const match = document.cookie.match(/(?:^|;\s*)ct0=([^;]+)/);
    if (!match) return "";
    try {
        return decodeURIComponent(match[1]);
    } catch {
        return match[1];
    }
}

export async function waitForAuth(
    timeoutMs = 12000,
    cancellable = false,
): Promise<void> {
    const deadline = Date.now() + timeoutMs;
    while (!authState?.bearerToken && Date.now() < deadline) {
        if (cancellable && bulk.cancelled) throw new CancelledError();
        await delay(200);
    }
    if (!authState?.bearerToken) {
        throw new Error("X auth not captured. Reload X, then try again.");
    }
}
