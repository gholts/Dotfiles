interface ResolutionInfo {
    Resolution: string;
    FrameRate: number | string | undefined;
    Codecs: string;
    Url: string;
}

interface StreamInfo {
    ChannelName: string;
    IsShowingAd: boolean;
    LastPlayerReload: number;
    EncodingsM3U8: string;
    ModifiedM3U8: string | null;
    IsUsingModifiedM3U8: boolean;
    UsherParams: string;
    RequestedAds: Set<string>;
    Urls: Record<string, ResolutionInfo>;
    ResolutionList: ResolutionInfo[];
    BackupEncodingsM3U8Cache: Record<string, string | null>;
    ActiveBackupPlayerType: string | null;
    IsMidroll: boolean;
    IsStrippingAdSegments: boolean;
    NumStrippedAdSegments: number;
}

interface WorkerFetchRequest {
    id: string;
    url: string;
    options: RequestInit;
}

interface WorkerFetchResponse {
    id: string;
    status?: number;
    statusText?: string;
    headers?: Record<string, string>;
    body?: string;
    error?: string;
}

interface AdBannerData {
    hasAds: boolean;
    isMidroll?: boolean;
    isStrippingAdSegments?: boolean;
}

declare var AdSignifier: string;
declare var ClientID: string;
declare var BackupPlayerTypes: string[];
declare var FallbackPlayerType: string;
declare var ForceAccessTokenPlayerType: string;
declare var SkipPlayerReloadOnHevc: boolean;
declare var AlwaysReloadPlayerOnAd: boolean;
declare var ReloadPlayerAfterAd: boolean;
declare var PlayerReloadMinimalRequestsTime: number;
declare var PlayerReloadMinimalRequestsPlayerIndex: number;
declare var HasTriggeredPlayerReload: boolean;
declare var StreamInfos: Record<string, StreamInfo | null>;
declare var StreamInfosByUrl: Record<string, StreamInfo>;
declare var GQLDeviceID: string | null;
declare var ClientVersion: string | null;
declare var ClientSession: string | null;
declare var ClientIntegrityHeader: string | null;
declare var AuthorizationHeader: string | null | undefined;
declare var SimulatedAdsDepth: number;
declare var PlayerBufferingFix: boolean;
declare var PlayerBufferingDelay: number;
declare var PlayerBufferingSameStateCount: number;
declare var PlayerBufferingDangerZone: number;
declare var PlayerBufferingDoPlayerReload: boolean;
declare var PlayerBufferingMinRepeatDelay: number;
declare var PlayerBufferingPrerollCheckEnabled: boolean;
declare var PlayerBufferingPrerollCheckOffset: number;
declare var V2API: boolean;
declare var IsAdStrippingEnabled: boolean;
declare var AdSegmentCache: Map<string, number>;
declare var AllSegmentsAreAdSegments: boolean;
declare var pendingFetchRequests: Map<
    string,
    { resolve(response: Response): void; reject(error: Error): void }
>;
declare function postMessage(message: unknown): void;

declare var unsafeWindow: (Window & typeof globalThis) | undefined;
declare var GM_getValue:
    ((key: string, fallback?: unknown) => unknown) | undefined;
declare var GM_setValue: ((key: string, value: unknown) => void) | undefined;
declare var GM_registerMenuCommand:
    ((label: string, callback: () => void) => string | number) | undefined;
declare var GM_unregisterMenuCommand:
    ((id: string | number) => void) | undefined;
