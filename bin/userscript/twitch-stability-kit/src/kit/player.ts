import { getFiber, type Fiber } from "../react";
import { isEmbed, isVisible } from "./env";

export interface Quality {
    group?: string;
    name?: string;
    quality?: string;
    label?: string;
    displayName?: string;
    height?: number;
    frameRate?: number;
    framerate?: number;
}

interface QualityPlayer {
    getQualities(): Quality[];
    setQuality(quality: Quality, adaptive: boolean): void;
    getQuality?(): Quality;
    isAutoQualityMode?(): boolean;
    setAutoQualityMode(enabled: boolean): void;
}

export const PLAYER_ROOT_SELECTOR =
    '[data-a-target="video-player"], [data-a-target="player-container"], .video-player';

let lastMainVideo: HTMLVideoElement | null = null;

export function getPlayerRoot(): HTMLElement | null {
    const root = document.querySelector<HTMLElement>(PLAYER_ROOT_SELECTOR);
    if (root) return root;
    return isEmbed ? document.body : null;
}

export function getMainVideo(): HTMLVideoElement | null {
    const root = getPlayerRoot();
    const pipVideo =
        document.pictureInPictureElement as HTMLVideoElement | null;
    if (pipVideo?.tagName === "VIDEO" && pipVideo.isConnected) {
        lastMainVideo = pipVideo;
        return pipVideo;
    }
    if (!root) return lastMainVideo?.isConnected ? lastMainVideo : null;
    const video = [...root.querySelectorAll("video")].find(
        (video) => isVisible(video) && !video.closest('[class*="carousel"]'),
    );
    if (video) {
        lastMainVideo = video;
        return video;
    }
    return root.contains(lastMainVideo) ? lastMainVideo : null;
}

export function findPlayer(): QualityPlayer | null {
    for (
        let node: Fiber | null | undefined = getFiber(getPlayerRoot());
        node;
        node = node.return
    ) {
        for (const value of [
            node.memoizedProps,
            node.memoizedProps?.value,
            node.stateNode,
            node.stateNode?.props,
        ]) {
            const player =
                value?.mediaPlayerInstance ||
                value?.playerInstance ||
                value?.player ||
                value;
            for (const candidate of [player, player?.core]) {
                if (
                    typeof candidate?.getQualities === "function" &&
                    typeof candidate?.setQuality === "function"
                )
                    return candidate;
            }
        }
    }
    return null;
}
