import { declareOptions } from "./options";
import { adPage, twitchWorkers } from "./page";
import { doTwitchPlayerTask, updateAdblockBanner } from "./player";
import {
    createVodFetch,
    getAccessToken,
    getServerTimeFromM3u8,
    getStreamUrlForResolution,
    getWasmWorkerJs,
    gqlRequest,
    hookWorkerFetch,
    parseAttributes,
    processM3U8,
    replaceServerTimeInM3u8,
    stripAdSegments,
} from "./worker";

type WorkerClass = typeof Worker;

const workerStringConflicts = ["twitch", "isVariantA"];
const workerStringReinsert = ["isVariantA", "besuper/", "${patch_url}"];

const workerSources = [
    stripAdSegments,
    getStreamUrlForResolution,
    processM3U8,
    hookWorkerFetch,
    createVodFetch,
    declareOptions,
    getAccessToken,
    gqlRequest,
    parseAttributes,
    getWasmWorkerJs,
    getServerTimeFromM3u8,
    replaceServerTimeInM3u8,
];

function getCleanWorker(worker: WorkerClass): WorkerClass {
    let root: WorkerClass | null = null;
    let parent: object | null = null;
    let proto: any = worker;
    while (proto) {
        const workerString = proto.toString();
        if (workerStringConflicts.some((x) => workerString.includes(x))) {
            if (parent !== null) {
                Object.setPrototypeOf(parent, Object.getPrototypeOf(proto));
            }
        } else {
            if (root === null) {
                root = proto;
            }
            parent = proto;
        }
        proto = Object.getPrototypeOf(proto);
    }
    return root as WorkerClass;
}

function getWorkersForReinsert(worker: WorkerClass): object[] {
    const result: object[] = [];
    let proto: any = worker;
    while (proto) {
        const workerString = proto.toString();
        if (workerStringReinsert.some((x) => workerString.includes(x))) {
            result.push(proto);
        }
        proto = Object.getPrototypeOf(proto);
    }
    return result;
}

function reinsertWorkers(worker: WorkerClass, reinsert: object[]): WorkerClass {
    let parent: object = worker;
    for (let i = 0; i < reinsert.length; i++) {
        Object.setPrototypeOf(reinsert[i], parent);
        parent = reinsert[i];
    }
    return parent as WorkerClass;
}

function isValidWorker(worker: WorkerClass): boolean {
    const workerString = worker.toString();
    return (
        !workerStringConflicts.some((x) => workerString.includes(x)) ||
        workerStringReinsert.some((x) => workerString.includes(x))
    );
}

function workerSource(twitchBlobUrl: string): string {
    return `
        const pendingFetchRequests = new Map();
        ${workerSources.map(String).join("\n")}
        const workerString = ${getWasmWorkerJs.name}('${twitchBlobUrl.replaceAll("'", "%27")}');
        ${declareOptions.name}(self);
        GQLDeviceID = ${GQLDeviceID ? "'" + GQLDeviceID + "'" : null};
        AuthorizationHeader = ${AuthorizationHeader ? "'" + AuthorizationHeader + "'" : undefined};
        ClientIntegrityHeader = ${ClientIntegrityHeader ? "'" + ClientIntegrityHeader + "'" : null};
        ClientVersion = ${ClientVersion ? "'" + ClientVersion + "'" : null};
        ClientSession = ${ClientSession ? "'" + ClientSession + "'" : null};
        self.addEventListener('message', function(e) {
            if (e.data.key == 'UpdateClientVersion') {
                ClientVersion = e.data.value;
            } else if (e.data.key == 'UpdateClientSession') {
                ClientSession = e.data.value;
            } else if (e.data.key == 'UpdateClientId') {
                ClientID = e.data.value;
            } else if (e.data.key == 'UpdateDeviceId') {
                GQLDeviceID = e.data.value;
            } else if (e.data.key == 'UpdateClientIntegrityHeader') {
                ClientIntegrityHeader = e.data.value;
            } else if (e.data.key == 'UpdateAuthorizationHeader') {
                AuthorizationHeader = e.data.value;
            } else if (e.data.key == 'FetchResponse') {
                const responseData = e.data.value;
                if (pendingFetchRequests.has(responseData.id)) {
                    const { resolve, reject } = pendingFetchRequests.get(responseData.id);
                    pendingFetchRequests.delete(responseData.id);
                    if (responseData.error) {
                        reject(new Error(responseData.error));
                    } else {
                        resolve(new Response(responseData.body, {
                            status: responseData.status,
                            statusText: responseData.statusText,
                            headers: responseData.headers
                        }));
                    }
                }
            } else if (e.data.key == 'TriggeredPlayerReload') {
                HasTriggeredPlayerReload = true;
            } else if (e.data.key == 'SimulateAds') {
                SimulatedAdsDepth = e.data.value;
                console.log('SimulatedAdsDepth: ' + SimulatedAdsDepth);
            } else if (e.data.key == 'AllSegmentsAreAdSegments') {
                AllSegmentsAreAdSegments = !AllSegmentsAreAdSegments;
                console.log('AllSegmentsAreAdSegments: ' + AllSegmentsAreAdSegments);
            }
        });
        ${hookWorkerFetch.name}();
        eval(workerString);
    `;
}

async function handleWorkerFetchRequest(
    fetchRequest: WorkerFetchRequest,
): Promise<WorkerFetchResponse> {
    try {
        const response = await adPage.realFetch(fetchRequest.url, {
            ...fetchRequest.options,
            signal: AbortSignal.timeout(10000),
        });
        return {
            id: fetchRequest.id,
            status: response.status,
            statusText: response.statusText,
            headers: Object.fromEntries(response.headers.entries()),
            body: await response.text(),
        };
    } catch (error) {
        return { id: fetchRequest.id, error: (error as Error).message };
    }
}

export function hookWindowWorker(): void {
    const reinsert = getWorkersForReinsert(adPage.Worker);
    const newWorker = class Worker extends getCleanWorker(adPage.Worker) {
        declare twitchKitBlobUrl?: string;
        constructor(scriptURL: string | URL, options?: WorkerOptions) {
            const twitchBlobUrl = String(scriptURL);
            let isTwitchWorker = false;
            try {
                isTwitchWorker =
                    options?.type !== "module" &&
                    new URL(twitchBlobUrl).origin.endsWith(".twitch.tv");
            } catch {}
            if (!isTwitchWorker) {
                super(twitchBlobUrl, options);
                return;
            }
            const blobUrl = URL.createObjectURL(
                new Blob([workerSource(twitchBlobUrl)]),
            );
            try {
                super(blobUrl, options);
            } catch (error) {
                URL.revokeObjectURL(blobUrl);
                throw error;
            }
            this.twitchKitBlobUrl = blobUrl;
            this.addEventListener(
                "message",
                () => URL.revokeObjectURL(blobUrl),
                {
                    once: true,
                },
            );
            this.addEventListener("error", () => URL.revokeObjectURL(blobUrl), {
                once: true,
            });
            twitchWorkers.add(this);
            this.addEventListener("message", (e) => {
                if (e.data.key == "UpdateAdBlockBanner") {
                    updateAdblockBanner(e.data);
                } else if (e.data.key == "PauseResumePlayer") {
                    doTwitchPlayerTask(true, false);
                } else if (e.data.key == "ReloadPlayer") {
                    doTwitchPlayerTask(false, true);
                }
            });
            this.addEventListener("message", async (event) => {
                if (event.data.key == "FetchRequest") {
                    const responseData = await handleWorkerFetchRequest(
                        event.data.value,
                    );
                    this.postMessage({
                        key: "FetchResponse",
                        value: responseData,
                    });
                }
            });
        }
        terminate(): void {
            twitchWorkers.delete(this);
            if (this.twitchKitBlobUrl)
                URL.revokeObjectURL(this.twitchKitBlobUrl);
            return super.terminate();
        }
    };
    let workerInstance = reinsertWorkers(newWorker, reinsert);
    Object.defineProperty(adPage, "Worker", {
        get() {
            return workerInstance;
        },
        set(value: WorkerClass) {
            if (isValidWorker(value)) {
                workerInstance = value;
            } else {
                console.log("Attempt to set twitch worker denied");
            }
        },
    });
}
