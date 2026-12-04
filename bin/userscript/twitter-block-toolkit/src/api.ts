import { authState, getCsrfToken, waitForAuth } from "./auth";
import { API_PATH } from "./constants";
import { CancelledError, bulk, cancellableDelay, delay } from "./state";

interface BlockOptions {
    cancellable?: boolean;
    onRateLimit?: (waitMs: number) => void;
}

function rateLimitDelay(response: Response): number {
    const reset = Number(response.headers.get("x-rate-limit-reset"));
    if (Number.isFinite(reset) && reset > 0) {
        return Math.max(5000, reset * 1000 - Date.now() + 1500);
    }

    const retryAfter = Number(response.headers.get("retry-after"));
    if (Number.isFinite(retryAfter) && retryAfter > 0) {
        return retryAfter * 1000 + 500;
    }
    return 60000;
}

async function responseError(response: Response): Promise<string> {
    let detail = "";
    try {
        const payload = await response.json();
        detail =
            payload?.errors?.[0]?.message ||
            payload?.error ||
            payload?.detail ||
            "";
    } catch {}
    return `X block request failed (${response.status}${detail ? `: ${detail}` : ""})`;
}

export async function blockAccount(
    userId: string,
    options: BlockOptions = {},
): Promise<void> {
    await waitForAuth(12000, Boolean(options.cancellable));
    if (!authState?.nativeFetch) throw new Error("X fetch API unavailable.");
    if (!userId) throw new Error("No X account identifier found.");

    for (let attempt = 0; attempt < 5; attempt++) {
        if (options.cancellable && bulk.cancelled) throw new CancelledError();

        const csrfToken = getCsrfToken();
        if (!csrfToken) throw new Error("X CSRF token unavailable. Reload X.");

        const body = new URLSearchParams();
        body.set("user_id", userId);
        body.set("skip_status", "1");
        body.set("include_entities", "0");

        const response = await authState.nativeFetch(
            `${location.origin}${API_PATH}`,
            {
                method: "POST",
                credentials: "include",
                headers: {
                    authorization: authState.bearerToken,
                    "content-type": "application/x-www-form-urlencoded",
                    "x-csrf-token": csrfToken,
                    "x-twitter-active-user": "yes",
                    "x-twitter-auth-type": "OAuth2Session",
                    "x-twitter-client-language":
                        document.documentElement.lang || "en",
                },
                body: body.toString(),
            },
        );

        if (response.ok) return;

        const wait = options.cancellable ? cancellableDelay : delay;
        if (response.status === 429 && attempt < 4) {
            const waitMs = rateLimitDelay(response);
            options.onRateLimit?.(waitMs);
            await wait(waitMs);
            continue;
        }

        if (response.status >= 500 && attempt < 4) {
            await wait(2000 * (attempt + 1));
            continue;
        }

        throw new Error(await responseError(response));
    }
}
