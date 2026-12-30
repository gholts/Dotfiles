const MAX_RATE = 400;

type PlayerResponse = {
    playerConfig?: {
        granularVariableSpeedConfig?: {
            maximumPlaybackRate?: number;
            defaultPlaybackRateOptions?: { isPremiumUpsell?: boolean }[];
        };
    };
};
type WatchResponse = {
    playerOverlays?: {
        playerOverlayRenderer?: {
            showPlaybackRateUpsellPanelCommand?: unknown;
        };
    };
};
type Payload = PlayerResponse &
    WatchResponse & {
        playerResponse?: PlayerResponse;
        response?: WatchResponse;
        watchNextResponse?: WatchResponse;
    };

function unlockPlayer(player: PlayerResponse | undefined) {
    const config = player?.playerConfig?.granularVariableSpeedConfig;
    const maximum = config?.maximumPlaybackRate;
    if (!config || !maximum || maximum >= MAX_RATE) return;
    config.maximumPlaybackRate = MAX_RATE;
    const options = config.defaultPlaybackRateOptions;
    if (!Array.isArray(options)) return;
    for (const option of options) option.isPremiumUpsell = false;
}

function unlockWatch(watch: WatchResponse | undefined) {
    const overlay = watch?.playerOverlays?.playerOverlayRenderer;
    if (overlay) delete overlay.showPlaybackRateUpsellPanelCommand;
}

function unlock<T>(value: T): T {
    if (!value || typeof value !== "object") return value;
    for (const item of (Array.isArray(value) ? value : [value]) as Payload[]) {
        if (!item || typeof item !== "object") continue;
        unlockPlayer(item);
        unlockPlayer(item.playerResponse);
        unlockWatch(item);
        unlockWatch(item.response);
        unlockWatch(item.watchNextResponse);
    }
    return value;
}

function trapGlobal(name: string) {
    let current: unknown;
    Object.defineProperty(window, name, {
        configurable: true,
        enumerable: true,
        get: () => current,
        set: (value) => {
            current = unlock(value);
        },
    });
}

export function unlockSpeed() {
    trapGlobal("ytInitialPlayerResponse");
    trapGlobal("ytInitialData");
    JSON.parse = new Proxy(JSON.parse, {
        apply: (target, self, args) =>
            unlock(Reflect.apply(target, self, args)),
    });
    Response.prototype.json = new Proxy(Response.prototype.json, {
        apply: (target, self, args) =>
            Reflect.apply(target, self, args).then(unlock),
    });
}
