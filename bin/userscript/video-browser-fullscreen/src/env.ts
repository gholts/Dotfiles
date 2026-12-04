export interface Instance {
    blockRapidClick(requestId: string | null): void;
    escapeFromDescendant(childWindow: unknown, requestId?: string): boolean;
    exit(): boolean;
    hasVideo(): boolean;
    recordDescendantActivation(requestId: unknown): void;
}

export const INSTANCE_KEY: unique symbol = Symbol.for(
    "local.videoBrowserFullscreen.instance",
);

declare global {
    interface Window {
        [INSTANCE_KEY]?: Instance;
    }
}

export const TARGET_ATTR = "data-video-browser-fullscreen";
export const ROOT_ATTR = "data-video-browser-fullscreen-active";
export const STYLE_ATTR = "data-video-browser-fullscreen-style";
export const FRAME_MESSAGE_KEY = "__videoBrowserFullscreenFrameMessage";
export const MAX_Z_INDEX = "2147483647";
export const pageWindow =
    typeof exportFunction === "function" && window.wrappedJSObject
        ? window.wrappedJSObject
        : null;
export const FRAME_VIDEO_HINT_PATTERN =
    /(?:^|[./?&=_-])(?:media|player|twitch|video|vimeo|youtube)(?=$|[./?&=_-])/i;
export const PLAYER_HINT_PATTERN =
    /(^|[\s_-])(controls?|fullscreen|jwplayer|media|player|plyr|shaka|video|vjs|ytp)(?=$|[\s_-])/i;

export function now(): number {
    try {
        return performance.now();
    } catch {
        return Date.now();
    }
}
