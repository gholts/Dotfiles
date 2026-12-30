type QualityData = {
    quality: string;
    formatId?: string;
    isPlayable?: boolean;
};

export type Player = HTMLElement & {
    getAvailableQualityData?: () => QualityData[];
    getDuration?: () => number;
    getVideoData?: () => { video_id?: string } | undefined;
    seekTo?: (seconds: number, allowSeekAhead: boolean) => void;
    seekToTimeWithAnimation?: (milliseconds: number, label: string) => void;
    setPlaybackQualityRange?: (
        minimum: string,
        maximum: string,
        formatId?: string,
    ) => void;
};

export function mainPlayer(event: Event) {
    const video = event.target;
    if (!(video instanceof HTMLVideoElement)) return;
    const player = video.closest<Player>("#movie_player");
    return player && { player, video };
}

export function isAd(player: Player) {
    return player.classList.contains("ad-showing");
}
