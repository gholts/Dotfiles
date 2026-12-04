import { CONFIG } from "./config";
import { isDocumentHidden } from "./env";
import { getMainVideo } from "./player";

let wakeLock: WakeLockSentinel | null = null;
let wakeLockRequest: Promise<WakeLockSentinel> | null = null;
let wakeLockReleaseQueued = false;

export function releaseWakeLock(): void {
    wakeLockReleaseQueued = !!wakeLockRequest;
    const lock = wakeLock;
    wakeLock = null;
    if (!lock) return;
    try {
        lock.release().catch(() => {});
    } catch {}
}

export async function requestWakeLock(): Promise<void> {
    if (
        !CONFIG.wakeLock ||
        isDocumentHidden() ||
        getMainVideo()?.paused !== false ||
        wakeLock ||
        wakeLockRequest ||
        !navigator.wakeLock?.request
    )
        return;
    try {
        wakeLockRequest = navigator.wakeLock.request("screen");
        const lock = await wakeLockRequest;
        wakeLock = lock;
        lock.addEventListener(
            "release",
            () => {
                if (wakeLock === lock) wakeLock = null;
            },
            { once: true },
        );
    } catch {
    } finally {
        wakeLockRequest = null;
        if (wakeLockReleaseQueued || isDocumentHidden()) releaseWakeLock();
    }
}
