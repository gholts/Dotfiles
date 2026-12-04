export function getWasmWorkerJs(twitchBlobUrl: string): string {
    const req = new XMLHttpRequest();
    req.open("GET", twitchBlobUrl, false);
    req.overrideMimeType("text/javascript");
    req.send();
    return req.responseText;
}

export function createVodFetch(originalFetch: typeof fetch) {
    const qualities = [
        "chunked",
        "1080p60",
        "720p60",
        "480p30",
        "360p30",
        "160p30",
    ];
    async function request(url: string, init: RequestInit = {}) {
        const signal = init.signal
            ? AbortSignal.any([init.signal, AbortSignal.timeout(10000)])
            : AbortSignal.timeout(10000);
        return originalFetch(url, { ...init, signal });
    }
    async function unlock(vodId: string, signal?: AbortSignal | null) {
        const response = await request("https://gql.twitch.tv/gql", {
            method: "POST",
            signal,
            headers: {
                "Client-ID": "kimne78kx3ncx6brgo4mv6wki5h1ko",
                "Content-Type": "application/json",
            },
            body: JSON.stringify({
                query: "query($id:ID!){video(id:$id){broadcastType createdAt seekPreviewsURL owner{login}}}",
                variables: { id: vodId },
            }),
        });
        if (!response.ok) return null;
        const data = await response.json();
        const video = data.data?.video;
        if (data.errors?.length || !video?.seekPreviewsURL) return null;
        const preview = new URL(video.seekPreviewsURL);
        const parts = preview.pathname.split("/");
        const index = parts.findIndex((part) => part.includes("storyboards"));
        if (preview.protocol !== "https:" || index < 1) return null;
        const special = parts[index - 1];
        const type = video.broadcastType?.toLowerCase();
        let prefix = `${preview.origin}/${special}`;
        if (
            type === "upload" &&
            Date.parse(video.createdAt) < Date.now() - 7 * 86400000
        ) {
            prefix = `${preview.origin}/${video.owner.login}/${vodId}/${special}`;
        }
        const results = await Promise.all(
            qualities.map(async (quality, i) => {
                const url = `${prefix}/${quality}/${type === "highlight" ? `highlight-${vodId}` : "index-dvr"}.m3u8`;
                try {
                    const r = await request(url, { signal });
                    if (!r.ok || !(await r.text()).startsWith("#EXTM3U"))
                        return "";
                    const match = quality.match(/(\d+)p(\d+)/);
                    const height = match ? +match[1] : 0;
                    const resolution = height
                        ? `,RESOLUTION=${Math.round((height * 16) / 9 / 2) * 2}x${height},FRAME-RATE=${match![2]}`
                        : "";
                    return `#EXT-X-MEDIA:TYPE=VIDEO,GROUP-ID="${quality}",NAME="${quality}",AUTOSELECT=YES,DEFAULT=${i ? "NO" : "YES"}\n#EXT-X-STREAM-INF:BANDWIDTH=${[8500000, 6000000, 3500000, 1500000, 750000, 300000][i]},VIDEO="${quality}"${resolution}\n${url}\n`;
                } catch {
                    return "";
                }
            }),
        );
        const variants = results.join("");
        return variants ? `#EXTM3U\n${variants}` : null;
    }
    return async function (
        input: RequestInfo | URL,
        init?: RequestInit,
    ): Promise<Response> {
        const url =
            typeof input === "string"
                ? input
                : (input as Request).url || String(input);
        const response = await originalFetch(input, init);
        const vod = url.match(
            /^https:\/\/usher\.ttvnw\.net\/(?:api\/v2\/)?vod\/(\d+)\.m3u8(?:\?|$)/,
        );
        if (vod && [401, 403].includes(response.status)) {
            try {
                const playlist = await unlock(
                    vod[1],
                    init?.signal || (input as Request)?.signal,
                );
                if (playlist)
                    return new Response(playlist, {
                        headers: {
                            "Content-Type": "application/vnd.apple.mpegurl",
                        },
                    });
            } catch {}
        }
        return response;
    };
}

export function hookWorkerFetch(): void {
    console.log("hookWorkerFetch (vaft)");
    const realFetch = createVodFetch(fetch);
    const blankSegment =
        "data:video/mp4;base64,AAAAKGZ0eXBtcDQyAAAAAWlzb21tcDQyZGFzaGF2YzFpc282aGxzZgAABEltb292AAAAbG12aGQAAAAAAAAAAAAAAAAAAYagAAAAAAABAAABAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADAAABqHRyYWsAAABcdGtoZAAAAAMAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAQAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAURtZGlhAAAAIG1kaGQAAAAAAAAAAAAAAAAAALuAAAAAAFXEAAAAAAAtaGRscgAAAAAAAAAAc291bgAAAAAAAAAAAAAAAFNvdW5kSGFuZGxlcgAAAADvbWluZgAAABBzbWhkAAAAAAAAAAAAAAAkZGluZgAAABxkcmVmAAAAAAAAAAEAAAAMdXJsIAAAAAEAAACzc3RibAAAAGdzdHNkAAAAAAAAAAEAAABXbXA0YQAAAAAAAAABAAAAAAAAAAAAAgAQAAAAALuAAAAAAAAzZXNkcwAAAAADgICAIgABAASAgIAUQBUAAAAAAAAAAAAAAAWAgIACEZAGgICAAQIAAAAQc3R0cwAAAAAAAAAAAAAAEHN0c2MAAAAAAAAAAAAAABRzdHN6AAAAAAAAAAAAAAAAAAAAEHN0Y28AAAAAAAAAAAAAAeV0cmFrAAAAXHRraGQAAAADAAAAAAAAAAAAAAACAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAoAAAAFoAAAAAAGBbWRpYQAAACBtZGhkAAAAAAAAAAAAAAAAAA9CQAAAAABVxAAAAAAALWhkbHIAAAAAAAAAAHZpZGUAAAAAAAAAAAAAAABWaWRlb0hhbmRsZXIAAAABLG1pbmYAAAAUdm1oZAAAAAEAAAAAAAAAAAAAACRkaW5mAAAAHGRyZWYAAAAAAAAAAQAAAAx1cmwgAAAAAQAAAOxzdGJsAAAAoHN0c2QAAAAAAAAAAQAAAJBhdmMxAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAoABaABIAAAASAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAGP//AAAAOmF2Y0MBTUAe/+EAI2dNQB6WUoFAX/LgLUBAQFAAAD6AAA6mDgAAHoQAA9CW7y4KAQAEaOuPIAAAABBzdHRzAAAAAAAAAAAAAAAQc3RzYwAAAAAAAAAAAAAAFHN0c3oAAAAAAAAAAAAAAAAAAAAQc3RjbwAAAAAAAAAAAAAASG12ZXgAAAAgdHJleAAAAAAAAAABAAAAAQAAAC4AAAAAAoAAAAAAACB0cmV4AAAAAAAAAAIAAAABAACCNQAAAAACQAAA";
    self.fetch = async function (
        input: RequestInfo | URL,
        options?: RequestInit,
    ): Promise<Response> {
        if (typeof input === "string") input = input.trimEnd();
        let url = input instanceof Request ? input.url : String(input);
        if (AdSegmentCache.has(url)) return realFetch(blankSegment, options);
        if (
            url.includes("/channel/hls/") &&
            !url.includes("picture-by-picture")
        ) {
            V2API = url.includes("/api/v2/");
            const parsed = new URL(url);
            const channelName = parsed.pathname.match(/([^\/]+)\.m3u8$/)?.[1];
            if (!channelName) return realFetch(input, options);
            if (ForceAccessTokenPlayerType) {
                parsed.searchParams.delete("parent_domains");
                url = parsed.href;
                input =
                    input instanceof Request ? new Request(url, input) : url;
            }
            const response = await realFetch(input, options);
            if (response.status !== 200) return response;
            const encodingsM3u8 = await response.text();
            const serverTime = getServerTimeFromM3u8(encodingsM3u8);
            let streamInfo = StreamInfos[channelName];
            const cachedUrl = streamInfo?.EncodingsM3U8?.match(
                /^https:.*\.m3u8(?:\?[^\r\n]*)?$/m,
            )?.[0];
            if (
                streamInfo?.EncodingsM3U8 &&
                (!cachedUrl || (await realFetch(cachedUrl)).status !== 200)
            ) {
                streamInfo = null;
            }
            if (streamInfo == null || streamInfo.EncodingsM3U8 == null) {
                StreamInfos[channelName] = streamInfo = {
                    ChannelName: channelName,
                    IsShowingAd: false,
                    LastPlayerReload: 0,
                    EncodingsM3U8: encodingsM3u8,
                    ModifiedM3U8: null,
                    IsUsingModifiedM3U8: false,
                    UsherParams: new URL(url).search,
                    RequestedAds: new Set(),
                    Urls: {},
                    ResolutionList: [],
                    BackupEncodingsM3U8Cache: {},
                    ActiveBackupPlayerType: null,
                    IsMidroll: false,
                    IsStrippingAdSegments: false,
                    NumStrippedAdSegments: 0,
                };
                const lines = encodingsM3u8.replaceAll("\r", "").split("\n");
                for (let i = 0; i < lines.length - 1; i++) {
                    if (
                        lines[i].startsWith("#EXT-X-STREAM-INF") &&
                        lines[i + 1].includes(".m3u8")
                    ) {
                        const attributes = parseAttributes(lines[i]);
                        const resolution = attributes["RESOLUTION"] as string;
                        if (resolution) {
                            const resolutionInfo: ResolutionInfo = {
                                Resolution: resolution,
                                FrameRate: attributes["FRAME-RATE"],
                                Codecs: (attributes["CODECS"] as string) || "",
                                Url: lines[i + 1],
                            };
                            streamInfo.Urls[lines[i + 1]] = resolutionInfo;
                            streamInfo.ResolutionList.push(resolutionInfo);
                        }
                        StreamInfosByUrl[lines[i + 1]] = streamInfo;
                    }
                }
                const nonHevcResolutionList = streamInfo.ResolutionList.filter(
                    (element) =>
                        element.Codecs.startsWith("avc") ||
                        element.Codecs.startsWith("av0"),
                );
                if (
                    AlwaysReloadPlayerOnAd ||
                    (nonHevcResolutionList.length > 0 &&
                        streamInfo.ResolutionList.some(
                            (element) =>
                                element.Codecs.startsWith("hev") ||
                                element.Codecs.startsWith("hvc"),
                        ) &&
                        !SkipPlayerReloadOnHevc)
                ) {
                    if (nonHevcResolutionList.length > 0) {
                        for (let i = 0; i < lines.length - 1; i++) {
                            if (!lines[i].startsWith("#EXT-X-STREAM-INF"))
                                continue;
                            const resSettings = parseAttributes(
                                lines[i].substring(lines[i].indexOf(":") + 1),
                            );
                            const codecs = resSettings["CODECS"] as
                                string | undefined;
                            if (
                                !codecs?.startsWith("hev") &&
                                !codecs?.startsWith("hvc")
                            )
                                continue;
                            const oldResolution = resSettings[
                                "RESOLUTION"
                            ] as string;
                            const [targetWidth, targetHeight] = oldResolution
                                .split("x")
                                .map(Number);
                            const newResolutionInfo =
                                nonHevcResolutionList.sort((a, b) => {
                                    const [widthA, heightA] =
                                        a.Resolution.split("x").map(Number);
                                    const [widthB, heightB] =
                                        b.Resolution.split("x").map(Number);
                                    return (
                                        Math.abs(
                                            widthA * heightA -
                                                targetWidth * targetHeight,
                                        ) -
                                        Math.abs(
                                            widthB * heightB -
                                                targetWidth * targetHeight,
                                        )
                                    );
                                })[0];
                            console.log(
                                "ModifiedM3U8 swap " +
                                    codecs +
                                    " to " +
                                    newResolutionInfo.Codecs +
                                    " oldRes:" +
                                    oldResolution +
                                    " newRes:" +
                                    newResolutionInfo.Resolution,
                            );
                            lines[i] = lines[i].replace(
                                /CODECS="[^"]+"/,
                                `CODECS="${newResolutionInfo.Codecs}"`,
                            );
                            lines[i + 1] =
                                newResolutionInfo.Url + " ".repeat(i + 1);
                        }
                    }
                    if (
                        nonHevcResolutionList.length > 0 ||
                        AlwaysReloadPlayerOnAd
                    ) {
                        streamInfo.ModifiedM3U8 = lines.join("\n");
                    }
                }
            }
            streamInfo.LastPlayerReload = Date.now();
            return new Response(
                replaceServerTimeInM3u8(
                    streamInfo.IsUsingModifiedM3U8
                        ? streamInfo.ModifiedM3U8!
                        : streamInfo.EncodingsM3U8,
                    serverTime,
                ),
            );
        }
        const response = await realFetch(input, options);
        if (response.status !== 200 || !/\.m3u8(?:\?|$)/.test(url))
            return response;
        let body = await response.text();
        if (/\/(?:index-dvr|highlight-\d+)\.m3u8(?:\?|$)/.test(url))
            body = body.replaceAll("-unmuted", "-muted");
        return new Response(await processM3U8(url, body, realFetch), {
            headers: { "Content-Type": "application/vnd.apple.mpegurl" },
        });
    };
}

export function getServerTimeFromM3u8(encodingsM3u8: string): string | null {
    if (V2API) {
        const matches = encodingsM3u8.match(
            /#EXT-X-SESSION-DATA:DATA-ID="SERVER-TIME",VALUE="([^"]+)"/,
        );
        return matches?.[1] ?? null;
    }
    const matches = encodingsM3u8.match('SERVER-TIME="([0-9.]+)"');
    return matches?.[1] ?? null;
}

export function replaceServerTimeInM3u8(
    encodingsM3u8: string,
    newServerTime: string | null,
): string {
    if (V2API) {
        return newServerTime
            ? encodingsM3u8.replace(
                  /(#EXT-X-SESSION-DATA:DATA-ID="SERVER-TIME",VALUE=")[^"]+(")/,
                  `$1${newServerTime}$2`,
              )
            : encodingsM3u8;
    }
    return newServerTime
        ? encodingsM3u8.replace(
              new RegExp('(SERVER-TIME=")[0-9.]+"'),
              `SERVER-TIME="${newServerTime}"`,
          )
        : encodingsM3u8;
}

export function stripAdSegments(
    textStr: string,
    stripAllSegments: boolean | string | null,
    streamInfo: StreamInfo,
): string {
    let hasStrippedAdSegments = false;
    const lines = textStr.replaceAll("\r", "").split("\n");
    const newAdUrl = "https://twitch.tv";
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i]
            .replaceAll(
                /(X-TV-TWITCH-AD-URL=")(?:[^"]*)(")/g,
                `$1${newAdUrl}$2`,
            )
            .replaceAll(
                /(X-TV-TWITCH-AD-CLICK-TRACKING-URL=")(?:[^"]*)(")/g,
                `$1${newAdUrl}$2`,
            );
        lines[i] = line;
        if (
            i < lines.length - 1 &&
            line.startsWith("#EXTINF") &&
            (!line.includes(",live") ||
                stripAllSegments ||
                AllSegmentsAreAdSegments)
        ) {
            const segmentUrl = lines[i + 1];
            if (!AdSegmentCache.has(segmentUrl)) {
                streamInfo.NumStrippedAdSegments++;
            }
            AdSegmentCache.set(segmentUrl, Date.now());
            hasStrippedAdSegments = true;
        }
        if (line.includes(AdSignifier)) {
            hasStrippedAdSegments = true;
        }
    }
    if (hasStrippedAdSegments) {
        for (let i = 0; i < lines.length; i++) {
            if (lines[i].startsWith("#EXT-X-TWITCH-PREFETCH:")) {
                lines[i] = "";
            }
        }
    } else {
        streamInfo.NumStrippedAdSegments = 0;
    }
    streamInfo.IsStrippingAdSegments = hasStrippedAdSegments;
    AdSegmentCache.forEach((value, key, map) => {
        if (value < Date.now() - 120000) {
            map.delete(key);
        }
    });
    return lines.join("\n");
}

export function getStreamUrlForResolution(
    encodingsM3u8: string,
    resolutionInfo: ResolutionInfo,
): string | null {
    const encodingsLines = encodingsM3u8.replaceAll("\r", "").split("\n");
    const [targetWidth, targetHeight] =
        resolutionInfo.Resolution.split("x").map(Number);
    let matchedResolutionUrl: string | null = null;
    let matchedFrameRate = false;
    let closestResolutionUrl: string | null = null;
    let closestResolutionDifference = Infinity;
    for (let i = 0; i < encodingsLines.length - 1; i++) {
        if (
            !encodingsLines[i].startsWith("#EXT-X-STREAM-INF") ||
            !encodingsLines[i + 1].includes(".m3u8")
        )
            continue;
        const attributes = parseAttributes(encodingsLines[i]);
        const resolution = attributes["RESOLUTION"] as string | undefined;
        const frameRate = attributes["FRAME-RATE"];
        if (!resolution) continue;
        if (
            resolution == resolutionInfo.Resolution &&
            (!matchedResolutionUrl ||
                (!matchedFrameRate && frameRate == resolutionInfo.FrameRate))
        ) {
            matchedResolutionUrl = encodingsLines[i + 1];
            matchedFrameRate = frameRate == resolutionInfo.FrameRate;
            if (matchedFrameRate) {
                return matchedResolutionUrl;
            }
        }
        const [width, height] = resolution.split("x").map(Number);
        const difference = Math.abs(
            width * height - targetWidth * targetHeight,
        );
        if (difference < closestResolutionDifference) {
            closestResolutionUrl = encodingsLines[i + 1];
            closestResolutionDifference = difference;
        }
    }
    return closestResolutionUrl;
}

export async function processM3U8(
    url: string,
    textStr: string,
    realFetch: typeof fetch,
): Promise<string> {
    const streamInfo = StreamInfosByUrl[url];
    if (!streamInfo) {
        return textStr;
    }
    if (HasTriggeredPlayerReload) {
        HasTriggeredPlayerReload = false;
        streamInfo.LastPlayerReload = Date.now();
    }
    const haveAdTags = textStr.includes(AdSignifier) || SimulatedAdsDepth > 0;
    if (haveAdTags) {
        streamInfo.IsMidroll =
            textStr.includes('"MIDROLL"') || textStr.includes('"midroll"');
        if (!streamInfo.IsShowingAd) {
            streamInfo.IsShowingAd = true;
            postMessage({
                key: "UpdateAdBlockBanner",
                isMidroll: streamInfo.IsMidroll,
                hasAds: streamInfo.IsShowingAd,
                isStrippingAdSegments: false,
            });
        }
        if (!streamInfo.IsMidroll) {
            const lines = textStr.replaceAll("\r", "").split("\n");
            for (let i = 0; i < lines.length; i++) {
                const line = lines[i];
                if (
                    line.startsWith("#EXTINF") &&
                    lines.length > i + 1 &&
                    !line.includes(",live") &&
                    !streamInfo.RequestedAds.has(lines[i + 1])
                ) {
                    streamInfo.RequestedAds.add(lines[i + 1]);
                    fetch(lines[i + 1])
                        .then((response) => response.blob())
                        .catch(() => {});
                    break;
                }
            }
        }
        const currentResolution = streamInfo.Urls[url];
        if (!currentResolution) {
            console.log(
                "Ads will leak due to missing resolution info for " + url,
            );
            return textStr;
        }
        const isHevc =
            currentResolution.Codecs.startsWith("hev") ||
            currentResolution.Codecs.startsWith("hvc");
        if (
            ((isHevc && !SkipPlayerReloadOnHevc) || AlwaysReloadPlayerOnAd) &&
            streamInfo.ModifiedM3U8 &&
            !streamInfo.IsUsingModifiedM3U8
        ) {
            streamInfo.IsUsingModifiedM3U8 = true;
            streamInfo.LastPlayerReload = Date.now();
            postMessage({ key: "ReloadPlayer" });
        }
        let backupPlayerType: string | null = null;
        let backupM3u8: string | null = null;
        let fallbackM3u8: string | null = null;
        let startIndex = 0;
        let isDoingMinimalRequests = false;
        if (
            streamInfo.LastPlayerReload >
            Date.now() - PlayerReloadMinimalRequestsTime
        ) {
            startIndex = PlayerReloadMinimalRequestsPlayerIndex;
            isDoingMinimalRequests = true;
        }
        for (
            let playerTypeIndex = startIndex;
            !backupM3u8 && playerTypeIndex < BackupPlayerTypes.length;
            playerTypeIndex++
        ) {
            const playerType = BackupPlayerTypes[playerTypeIndex];
            const realPlayerType = playerType.replace("-CACHED", "");
            const isFullyCachedPlayerType = playerType != realPlayerType;
            for (let i = 0; i < 2; i++) {
                let isFreshM3u8 = false;
                let encodingsM3u8 =
                    streamInfo.BackupEncodingsM3U8Cache[playerType];
                if (!encodingsM3u8) {
                    isFreshM3u8 = true;
                    try {
                        const accessTokenResponse = await getAccessToken(
                            streamInfo.ChannelName,
                            realPlayerType,
                        );
                        if (accessTokenResponse.status === 200) {
                            const accessToken =
                                await accessTokenResponse.json();
                            const urlInfo = new URL(
                                "https://usher.ttvnw.net/api/" +
                                    (V2API ? "v2/" : "") +
                                    "channel/hls/" +
                                    streamInfo.ChannelName +
                                    ".m3u8" +
                                    streamInfo.UsherParams,
                            );
                            urlInfo.searchParams.set(
                                "sig",
                                accessToken.data.streamPlaybackAccessToken
                                    .signature,
                            );
                            urlInfo.searchParams.set(
                                "token",
                                accessToken.data.streamPlaybackAccessToken
                                    .value,
                            );
                            const encodingsM3u8Response = await realFetch(
                                urlInfo.href,
                            );
                            if (encodingsM3u8Response.status === 200) {
                                encodingsM3u8 =
                                    streamInfo.BackupEncodingsM3U8Cache[
                                        playerType
                                    ] = await encodingsM3u8Response.text();
                            }
                        }
                    } catch {}
                }
                if (encodingsM3u8) {
                    try {
                        const streamM3u8Url = getStreamUrlForResolution(
                            encodingsM3u8,
                            currentResolution,
                        );
                        const streamM3u8Response = await realFetch(
                            streamM3u8Url!,
                        );
                        if (streamM3u8Response.status == 200) {
                            const m3u8Text = await streamM3u8Response.text();
                            if (m3u8Text) {
                                if (playerType == FallbackPlayerType) {
                                    fallbackM3u8 = m3u8Text;
                                }
                                if (
                                    (!m3u8Text.includes(AdSignifier) &&
                                        (SimulatedAdsDepth == 0 ||
                                            playerTypeIndex >=
                                                SimulatedAdsDepth - 1)) ||
                                    (!fallbackM3u8 &&
                                        playerTypeIndex >=
                                            BackupPlayerTypes.length - 1)
                                ) {
                                    backupPlayerType = playerType;
                                    backupM3u8 = m3u8Text;
                                    break;
                                }
                                if (isFullyCachedPlayerType) {
                                    break;
                                }
                                if (isDoingMinimalRequests) {
                                    backupPlayerType = playerType;
                                    backupM3u8 = m3u8Text;
                                    break;
                                }
                            }
                        }
                    } catch {}
                }
                streamInfo.BackupEncodingsM3U8Cache[playerType] = null;
                if (isFreshM3u8) {
                    break;
                }
            }
        }
        if (!backupM3u8 && fallbackM3u8) {
            backupPlayerType = FallbackPlayerType;
            backupM3u8 = fallbackM3u8;
        }
        if (backupM3u8) {
            textStr = backupM3u8;
            if (streamInfo.ActiveBackupPlayerType != backupPlayerType) {
                streamInfo.ActiveBackupPlayerType = backupPlayerType;
                console.log(
                    `Blocking${streamInfo.IsMidroll ? " midroll " : " "}ads (${backupPlayerType})`,
                );
            }
        }
        const stripHevc = isHevc && streamInfo.ModifiedM3U8;
        if (IsAdStrippingEnabled || stripHevc) {
            textStr = stripAdSegments(textStr, stripHevc, streamInfo);
        }
    } else if (streamInfo.IsShowingAd) {
        console.log("Finished blocking ads");
        streamInfo.IsShowingAd = false;
        streamInfo.IsStrippingAdSegments = false;
        streamInfo.NumStrippedAdSegments = 0;
        streamInfo.ActiveBackupPlayerType = null;
        if (streamInfo.IsUsingModifiedM3U8 || ReloadPlayerAfterAd) {
            streamInfo.IsUsingModifiedM3U8 = false;
            streamInfo.LastPlayerReload = Date.now();
            postMessage({ key: "ReloadPlayer" });
        } else {
            postMessage({ key: "PauseResumePlayer" });
        }
    }
    postMessage({
        key: "UpdateAdBlockBanner",
        isMidroll: streamInfo.IsMidroll,
        hasAds: streamInfo.IsShowingAd,
        isStrippingAdSegments: streamInfo.IsStrippingAdSegments,
        numStrippedAdSegments: streamInfo.NumStrippedAdSegments,
    });
    return textStr;
}

export function parseAttributes(str: string): Record<string, string | number> {
    return Object.fromEntries(
        str
            .split(/(?:^|,)((?:[^=]*)=(?:"[^"]*"|[^,]*))/)
            .filter(Boolean)
            .map((x) => {
                const idx = x.indexOf("=");
                const key = x.substring(0, idx);
                const value = x.substring(idx + 1);
                const num = Number(value);
                return [
                    key,
                    Number.isNaN(num)
                        ? value.startsWith('"')
                            ? JSON.parse(value)
                            : value
                        : num,
                ];
            }),
    );
}

export function getAccessToken(
    channelName: string,
    playerType: string,
): Promise<Response> {
    const body = {
        operationName: "PlaybackAccessToken",
        variables: {
            isLive: true,
            login: channelName,
            isVod: false,
            vodID: "",
            playerType: playerType,
            platform: playerType == "autoplay" ? "android" : "web",
        },
        extensions: {
            persistedQuery: {
                version: 1,
                sha256Hash:
                    "ed230aa1e33e07eebb8928504583da78a5173989fadfb1ac94be06a04f3cdbe9",
            },
        },
    };
    return gqlRequest(body, playerType);
}

export function gqlRequest(
    body: object,
    playerType: string,
): Promise<Response> {
    if (!GQLDeviceID) {
        GQLDeviceID = "";
        const dcharacters = "abcdefghijklmnopqrstuvwxyz0123456789";
        const dcharactersLength = dcharacters.length;
        for (let i = 0; i < 32; i++) {
            GQLDeviceID += dcharacters.charAt(
                Math.floor(Math.random() * dcharactersLength),
            );
        }
    }
    const headers = {
        "Client-ID": ClientID,
        "X-Device-Id": GQLDeviceID,
        Authorization: AuthorizationHeader,
        ...(ClientIntegrityHeader && {
            "Client-Integrity": ClientIntegrityHeader,
        }),
        ...(ClientVersion && { "Client-Version": ClientVersion }),
        ...(ClientSession && { "Client-Session-Id": ClientSession }),
    };
    return new Promise((resolve, reject) => {
        const requestId = Math.random().toString(36).substring(2, 15);
        const fetchRequest = {
            id: requestId,
            url: "https://gql.twitch.tv/gql",
            options: {
                method: "POST",
                body: JSON.stringify(body),
                headers,
            },
        };
        pendingFetchRequests.set(requestId, { resolve, reject });
        postMessage({ key: "FetchRequest", value: fetchRequest });
    });
}
