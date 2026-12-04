interface VaftPage extends Window {
    twitchAdSolutionsVersion?: number;
    realFetch: typeof fetch;
    reloadTwitchPlayer?: () => void;
    simulateAds?: (depth?: number) => void;
    allSegmentsAreAdSegments?: () => void;
}

export const adPage = (
    typeof unsafeWindow === "object" ? unsafeWindow : window
) as VaftPage & typeof globalThis;

export const flags = {
    isActivelyStrippingAds: false,
    localStorageHookFailed: false,
};

export const twitchWorkers = new Set<Worker>();

export function postTwitchWorkerMessage(key: string, value?: unknown): void {
    twitchWorkers.forEach((worker) => {
        worker.postMessage({ key: key, value: value });
    });
}
