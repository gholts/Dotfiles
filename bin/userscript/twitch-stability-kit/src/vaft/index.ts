import { hookFetch } from "./fetch";
import { declareOptions } from "./options";
import { adPage, postTwitchWorkerMessage } from "./page";
import { doTwitchPlayerTask, monitorPlayerBuffering } from "./player";
import { onContentLoaded } from "./visibility";
import { hookWindowWorker } from "./worker-hook";

const VAFT_VERSION = 24;

export function startVaft(): void {
    if (/^\/embed\/[^/]+\/chat\/?$/.test(location.pathname)) return;
    const activeVersion = adPage.twitchAdSolutionsVersion;
    if (typeof activeVersion !== "undefined" && activeVersion >= VAFT_VERSION) {
        console.log(
            "skipping vaft as there's another script active. ourVersion:" +
                VAFT_VERSION +
                " activeVersion:" +
                activeVersion,
        );
        return;
    }
    adPage.twitchAdSolutionsVersion = VAFT_VERSION;
    adPage.reloadTwitchPlayer = () => {
        doTwitchPlayerTask(false, true);
    };
    declareOptions(adPage);
    hookWindowWorker();
    hookFetch();
    if (PlayerBufferingFix) {
        monitorPlayerBuffering();
    }
    if (
        document.readyState === "complete" ||
        document.readyState === "interactive"
    ) {
        onContentLoaded();
    } else {
        adPage.addEventListener("DOMContentLoaded", () => onContentLoaded());
    }
    adPage.simulateAds = (depth) => {
        if (depth === undefined || depth < 0) {
            console.log(
                "Ad depth paramter required (0 = no simulated ad, 1+ = use backup player for given depth)",
            );
            return;
        }
        postTwitchWorkerMessage("SimulateAds", depth);
    };
    adPage.allSegmentsAreAdSegments = () => {
        postTwitchWorkerMessage("AllSegmentsAreAdSegments");
    };
}
