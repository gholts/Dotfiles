import { isAd, mainPlayer } from "./player";

let videoId: string | undefined;

function onReady(event: Event) {
    const player = mainPlayer(event)?.player;
    if (!player || isAd(player)) return;
    const id = player.getVideoData?.()?.video_id;
    if (!id || id === videoId) return;
    const best = player
        .getAvailableQualityData?.()
        .find(({ isPlayable }) => isPlayable);
    if (!best) return;
    videoId = id;
    player.setPlaybackQualityRange?.(best.quality, best.quality, best.formatId);
}

export function installAutoHd() {
    document.addEventListener("loadeddata", onReady, true);
    document.addEventListener("playing", onReady, true);
}
