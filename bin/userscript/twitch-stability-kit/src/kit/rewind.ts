/*
 * VOD lookup and CDN fallback adapted from:
 * https://github.com/Alban1911/TwitchRewind/tree/f06b5ba580387979370f2c777a47d2c67c594086
 * MIT License, Copyright (c) 2026 Alban1911
 */
import { getFiber } from "../react";
import { CONFIG } from "./config";
import { isEmbed, log, pageGlobal } from "./env";
import { getPlayerRoot } from "./player";

interface Content {
    type?: string;
    dvrVideoID?: string;
    isDVR?: boolean;
    vodID?: string;
    channelLogin?: string;
}

interface PlayerContext {
    setPlayerContent(content: Content): void;
    content?: Content;
    playbackID: unknown;
}

interface Session {
    channel: string;
    owner: PlayerContext["setPlayerContent"];
    abort: AbortController;
    nextCheck: number;
    misses: number;
    checking?: boolean;
    vodID?: string | null;
    original?: Content | null;
    installedID?: string | null;
}

interface PendingSeek {
    bar: Element;
    target: number;
}

let session: Session | null = null;
let pendingSeek: PendingSeek | null = null;

function context(): PlayerContext | null {
    for (
        let node = getFiber(getPlayerRoot());
        node;
        node = node.return ?? undefined
    ) {
        const value = node.memoizedProps?.value;
        if (
            typeof value?.setPlayerContent === "function" &&
            "playbackID" in value
        )
            return value;
    }
    return null;
}

function channelFromUrl(): string | null {
    if (isEmbed)
        return (
            new URLSearchParams(location.search)
                .get("channel")
                ?.toLowerCase() || null
        );
    return (
        location.pathname.match(/^\/([a-z0-9_]+)\/?$/i)?.[1].toLowerCase() ||
        null
    );
}

function current(s: Session): PlayerContext | null {
    const value = context();
    return session === s &&
        !s.abort.signal.aborted &&
        channelFromUrl() === s.channel &&
        value?.setPlayerContent === s.owner &&
        value.content?.channelLogin?.toLowerCase() === s.channel
        ? value
        : null;
}

function owns(s: Session, content: Content | undefined): boolean {
    return (
        !!s.installedID &&
        (content?.type === "live"
            ? content.dvrVideoID === s.installedID
            : !!content?.isDVR && content.vodID === s.installedID)
    );
}

function restore(s: Session): void {
    const value = context();
    if (
        value?.setPlayerContent === s.owner &&
        value.content?.channelLogin?.toLowerCase() === s.channel &&
        s.original &&
        owns(s, value.content)
    )
        value.setPlayerContent(s.original);
    s.original = null;
    s.installedID = null;
}

function reset(): void {
    pendingSeek = null;
    if (session) {
        restore(session);
        session.abort.abort();
        session = null;
    }
    delete document.documentElement.dataset.twitchKitRewinding;
}

async function request(
    s: Session,
    url: string,
    options: RequestInit = {},
): Promise<Response> {
    const response = await pageGlobal.fetch(url, {
        ...options,
        signal: AbortSignal.any([s.abort.signal, AbortSignal.timeout(10000)]),
    });
    if (!response.ok) throw new Error(`Rewind lookup: ${response.status}`);
    return response;
}

async function gql(
    s: Session,
    query: string,
    variables: Record<string, string>,
) {
    const response = await request(s, "https://gql.twitch.tv/gql", {
        method: "POST",
        headers: {
            "Client-ID": "kimne78kx3ncx6brgo4mv6wki5h1ko",
            "Content-Type": "application/json",
        },
        body: JSON.stringify({ query, variables }),
    });
    const result = await response.json();
    if (result.errors?.length || !result.data)
        throw new Error("Rewind lookup unavailable");
    return result.data;
}

async function verifyRecording(s: Session, id: string): Promise<void> {
    const data = await gql(
        s,
        'query($id:ID!){videoPlaybackAccessToken(id:$id,params:{platform:"web",playerBackend:"mediaplayer",playerType:"site"}){value signature}}',
        { id },
    );
    const token = data.videoPlaybackAccessToken;
    if (!token?.value || !token.signature)
        throw new Error("Recording unavailable");
    const params = new URLSearchParams({
        nauth: token.value,
        nauthsig: token.signature,
        allow_source: "true",
    });
    const response = await request(
        s,
        `https://usher.ttvnw.net/vod/${id}.m3u8?${params}`,
    );
    if (!(await response.text()).startsWith("#EXTM3U"))
        throw new Error("Invalid recording playlist");
}

function apply(s: Session, value = current(s)): void {
    const content = value?.content;
    if (!s.vodID || content?.type !== "live" || content.dvrVideoID === s.vodID)
        return;
    if (content.dvrVideoID && !owns(s, content)) return;
    if (!s.original) s.original = content;
    s.installedID = s.vodID;
    value!.setPlayerContent({ ...content, dvrVideoID: s.vodID });
}

async function check(s: Session): Promise<void> {
    if (s.checking || Date.now() < s.nextCheck) return;
    s.checking = true;
    s.nextCheck = Date.now() + 30000;
    try {
        const data = await gql(
            s,
            "query($login:String!){user(login:$login){videos(first:5,sort:TIME,type:ARCHIVE){edges{node{id status}}}}}",
            { login: s.channel },
        );
        const value = current(s);
        if (!value) return;
        const edges = data.user?.videos?.edges;
        if (data.user !== null && !Array.isArray(edges))
            throw new Error("Incomplete recording lookup");
        const id: string | undefined = edges?.find(
            (edge: { node?: { status?: string } }) =>
                edge.node?.status === "RECORDING",
        )?.node.id;
        if (!id) {
            if (++s.misses >= 2 && value.content?.type === "live") {
                restore(s);
                s.vodID = null;
            }
            return;
        }
        s.misses = 0;
        if (id !== s.vodID) {
            await verifyRecording(s, id);
            if (!current(s)) return;
            s.vodID = id;
        }
        apply(s);
    } catch (error) {
        if (!s.abort.signal.aborted)
            log("native rewind", (error as Error).message);
    } finally {
        s.checking = false;
    }
}

export function updateRewind(): void {
    if (pendingSeek && !pendingSeek.bar.isConnected) pendingSeek = null;
    const value = context();
    const content = value?.content;
    const route = channelFromUrl();
    if (!value && session) {
        if (!CONFIG.rewind || session.channel !== route) session.abort.abort();
        return;
    }
    const channel =
        CONFIG.rewind && content?.channelLogin?.toLowerCase() === route
            ? route
            : null;
    if (
        !channel ||
        (session &&
            (session.abort.signal.aborted ||
                session.channel !== channel ||
                session.owner !== value?.setPlayerContent))
    ) {
        reset();
    }
    if (content?.type !== "live" && content?.isDVR)
        document.documentElement.dataset.twitchKitRewinding = "1";
    else delete document.documentElement.dataset.twitchKitRewinding;
    if (!channel || !value || !content) return;
    if (!session && (content.type !== "live" || content.dvrVideoID)) return;
    if (!session)
        session = {
            channel,
            owner: value.setPlayerContent,
            abort: new AbortController(),
            nextCheck: 0,
            misses: 0,
        };
    apply(session, value);
    check(session);
}

export function seekBy(seconds: number): boolean {
    const content = context()?.content;
    if (
        !CONFIG.rewind ||
        !content?.channelLogin ||
        channelFromUrl() !== content.channelLogin.toLowerCase() ||
        !(content.type === "live" ? content.dvrVideoID : content.isDVR)
    )
        return false;
    const bar = getPlayerRoot()?.querySelector(
        '[data-a-target="player-seekbar"]',
    );
    if (!bar) return false;
    for (let node = getFiber(bar); node; node = node.return ?? undefined) {
        const props = node.memoizedProps;
        if (
            typeof props?.onThumbLocationChange !== "function" ||
            ![
                props.seekbarMin,
                props.seekbarMax,
                props.vodLength,
                props.thumbLocation,
            ].every(Number.isFinite) ||
            props.vodLength < props.seekbarMin
        )
            continue;
        const position =
            pendingSeek?.bar === bar ? pendingSeek.target : props.thumbLocation;
        let target = Math.max(props.seekbarMin, position + seconds);
        if (seconds < 0) target = Math.min(target, props.vodLength);
        else if (target >= props.vodLength) {
            const live =
                bar.parentElement?.parentElement?.querySelector<HTMLElement>(
                    '[role="button"]',
                );
            pendingSeek = null;
            if (live) live.click();
            return !!live || content.type === "live";
        }
        pendingSeek = { bar, target };
        props.onThumbLocationChange(target);
        return true;
    }
    return false;
}

export function cancelSeek(): void {
    pendingSeek = null;
}

export function finishSeek(video: HTMLVideoElement): void {
    if (
        pendingSeek &&
        !video.seeking &&
        Math.abs(video.currentTime - pendingSeek.target) < 1
    )
        pendingSeek = null;
}

export function isRewindActive(): boolean {
    const content = context()?.content;
    return content?.type !== "live" && !!content?.isDVR;
}

export function initRewind(): void {
    window.addEventListener("pagehide", reset);
}
