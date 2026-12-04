import { getFiber, type Fiber } from "../react";
import { flags, postTwitchWorkerMessage } from "./page";

interface PlayerAndState {
    player: any;
    state: any;
}

interface AdBlockDiv extends HTMLDivElement {
    P: HTMLParagraphElement;
}

let playerForMonitoringBuffering: PlayerAndState | null = null;

export const playerBufferState = {
    channelName: null as string | null,
    hasStreamStarted: false,
    position: 0,
    bufferedPosition: 0,
    bufferDuration: 0,
    numSame: 0,
    lastFixTime: 0,
    isLive: true,
};

export function monitorPlayerBuffering(): void {
    if (playerForMonitoringBuffering) {
        try {
            const player = playerForMonitoringBuffering.player;
            const state = playerForMonitoringBuffering.state;
            if (!player.core || !player.getHTMLVideoElement()?.isConnected) {
                playerForMonitoringBuffering = null;
            } else if (
                state.props?.content?.type === "live" &&
                !player.isPaused() &&
                !player.getHTMLVideoElement()?.ended &&
                playerBufferState.lastFixTime <=
                    Date.now() - PlayerBufferingMinRepeatDelay &&
                !flags.isActivelyStrippingAds
            ) {
                const m3u8Url = player.core?.state?.path;
                if (m3u8Url) {
                    const fileName = new URL(m3u8Url).pathname.split("/").pop();
                    if (fileName?.endsWith(".m3u8")) {
                        const channelName = fileName.slice(0, -5);
                        if (playerBufferState.channelName != channelName) {
                            playerBufferState.channelName = channelName;
                            playerBufferState.hasStreamStarted = false;
                            playerBufferState.numSame = 0;
                        }
                    }
                }
                if (player.getState() === "Playing") {
                    playerBufferState.hasStreamStarted = true;
                }
                const position = player.core?.state?.position;
                const bufferedPosition = player.core?.state?.bufferedPosition;
                const bufferDuration = player.getBufferDuration();
                if (position !== undefined && bufferedPosition !== undefined) {
                    if (
                        playerBufferState.hasStreamStarted &&
                        (!PlayerBufferingPrerollCheckEnabled ||
                            position > PlayerBufferingPrerollCheckOffset) &&
                        (playerBufferState.position == position ||
                            bufferDuration < PlayerBufferingDangerZone) &&
                        playerBufferState.bufferedPosition ==
                            bufferedPosition &&
                        playerBufferState.bufferDuration >= bufferDuration &&
                        (position != 0 ||
                            bufferedPosition != 0 ||
                            bufferDuration != 0)
                    ) {
                        playerBufferState.numSame++;
                        if (
                            playerBufferState.numSame ==
                            PlayerBufferingSameStateCount
                        ) {
                            console.log(
                                "Attempt to fix buffering position:" +
                                    playerBufferState.position +
                                    " bufferedPosition:" +
                                    playerBufferState.bufferedPosition +
                                    " bufferDuration:" +
                                    playerBufferState.bufferDuration,
                            );
                            doTwitchPlayerTask(
                                !PlayerBufferingDoPlayerReload,
                                PlayerBufferingDoPlayerReload,
                            );
                            playerBufferState.lastFixTime = Date.now();
                            playerBufferState.numSame = 0;
                        }
                    } else {
                        playerBufferState.numSame = 0;
                    }
                    playerBufferState.position = position;
                    playerBufferState.bufferedPosition = bufferedPosition;
                    playerBufferState.bufferDuration = bufferDuration;
                } else {
                    playerBufferState.numSame = 0;
                }
            }
        } catch (err) {
            console.error("error when monitoring player for buffering: " + err);
            playerForMonitoringBuffering = null;
        }
    }
    if (!playerForMonitoringBuffering) {
        playerForMonitoringBuffering = getPlayerAndState();
    }
    const isLive =
        playerForMonitoringBuffering?.state?.props?.content?.type === "live";
    if (playerBufferState.isLive && !isLive) {
        updateAdblockBanner({ hasAds: false });
    }
    playerBufferState.isLive = isLive;
    setTimeout(
        monitorPlayerBuffering,
        playerForMonitoringBuffering ? PlayerBufferingDelay : 3000,
    );
}

export function updateAdblockBanner(data: AdBannerData): void {
    const playerRootDiv = document.querySelector(".video-player");
    if (playerRootDiv == null) return;
    let adBlockDiv =
        playerRootDiv.querySelector<AdBlockDiv>(".adblock-overlay");
    if (adBlockDiv == null) {
        adBlockDiv = document.createElement("div") as AdBlockDiv;
        adBlockDiv.className = "adblock-overlay";
        adBlockDiv.innerHTML =
            '<div class="player-adblock-notice" style="color: white; background-color: rgba(0, 0, 0, 0.8); position: absolute; top: 0px; left: 0px; padding: 5px;"><p></p></div>';
        adBlockDiv.style.display = "none";
        adBlockDiv.P = adBlockDiv.querySelector("p")!;
        playerRootDiv.appendChild(adBlockDiv);
    }
    flags.isActivelyStrippingAds = !!data.isStrippingAdSegments;
    const label =
        "Blocking" +
        (data.isMidroll ? " midroll" : "") +
        " ads" +
        (data.isStrippingAdSegments ? " (stripping)" : "");
    if (adBlockDiv.P.textContent !== label) adBlockDiv.P.textContent = label;
    adBlockDiv.style.display =
        data.hasAds && playerBufferState.isLive ? "block" : "none";
}

function getPlayerAndState(): PlayerAndState | null {
    const root = getFiber(
        document.querySelector('[data-a-target="video-player"], .video-player'),
    );
    if (!root) return null;
    let player: any = null;
    for (let node: Fiber | null = root; node && !player; node = node.return) {
        player =
            node.memoizedProps?.mediaPlayerInstance ||
            node.memoizedProps?.value?.mediaPlayerInstance ||
            node.stateNode?.props?.mediaPlayerInstance;
    }
    player = player?.playerInstance || player;
    if (!player) return null;
    const queue: (Fiber | null)[] = [root];
    const seen = new Set<Fiber>();
    for (let i = 0; i < queue.length && seen.size < 1000; i++) {
        const node = queue[i];
        if (!node || seen.has(node)) continue;
        seen.add(node);
        const state = node.stateNode;
        if (state?.setSrc && state?.setInitialPlaybackSettings)
            return { player, state };
        if (node.return) queue.push(node.return);
        if (node.child) queue.push(node.child);
        if (node.sibling) queue.push(node.sibling);
    }
    return null;
}

export function doTwitchPlayerTask(
    isPausePlay: boolean,
    isReload: boolean,
): void {
    if (document.documentElement?.dataset.twitchKitRewinding) return;
    const playerAndState = getPlayerAndState();
    if (!playerAndState) {
        console.log("Could not find react root");
        return;
    }
    const player = playerAndState.player;
    const playerState = playerAndState.state;
    if (
        playerState.props?.content?.type &&
        playerState.props.content.type !== "live"
    )
        return;
    if (player.isPaused() || player.core?.paused) {
        return;
    }
    playerBufferState.lastFixTime = Date.now();
    playerBufferState.numSame = 0;
    if (isPausePlay) {
        player.pause();
        player.play();
        return;
    }
    if (!isReload) return;
    const lsKeyQuality = "video-quality";
    const lsKeyMuted = "video-muted";
    const lsKeyVolume = "volume";
    let currentQualityLS: string | null = null;
    let currentMutedLS: string | null = null;
    let currentVolumeLS: string | null = null;
    try {
        currentQualityLS = localStorage.getItem(lsKeyQuality);
        currentMutedLS = localStorage.getItem(lsKeyMuted);
        currentVolumeLS = localStorage.getItem(lsKeyVolume);
        if (flags.localStorageHookFailed && player?.core?.state) {
            localStorage.setItem(
                lsKeyMuted,
                JSON.stringify({ default: player.core.state.muted }),
            );
            localStorage.setItem(lsKeyVolume, player.core.state.volume);
        }
        if (
            flags.localStorageHookFailed &&
            player?.core?.state?.quality?.group
        ) {
            localStorage.setItem(
                lsKeyQuality,
                JSON.stringify({ default: player.core.state.quality.group }),
            );
        }
    } catch {}
    console.log("Reloading Twitch player");
    playerState.setSrc({
        isNewMediaPlayerInstance: true,
        refreshAccessToken: true,
    });
    postTwitchWorkerMessage("TriggeredPlayerReload");
    player.play();
    if (
        flags.localStorageHookFailed &&
        (currentQualityLS || currentMutedLS || currentVolumeLS)
    ) {
        setTimeout(() => {
            try {
                if (currentQualityLS)
                    localStorage.setItem(lsKeyQuality, currentQualityLS);
                if (currentMutedLS)
                    localStorage.setItem(lsKeyMuted, currentMutedLS);
                if (currentVolumeLS)
                    localStorage.setItem(lsKeyVolume, currentVolumeLS);
            } catch {}
        }, 3000);
    }
}
