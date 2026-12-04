import { CONFIG } from "./config";
import { pageGlobal } from "./env";
import { getFiber } from "../react";

interface Emote {
    src: string;
    width: number;
    overlay: boolean;
}

const CHAT =
    '[data-test-selector="chat-scrollable-area__message-container"], .video-chat__message-list-wrapper';
const TEXT = '.text-fragment[data-a-target="chat-message-text"]';

let template: HTMLImageElement | null = null;
let root: Element | null = null;
let channelID: string | null = null;
let observer: MutationObserver | null = null;
let controller: AbortController | null = null;
let emotes = new Map<string, Emote>();
let globals: Promise<Map<string, Emote>> | null = null;

function emoteImage(): HTMLImageElement {
    template ||= Object.assign(document.createElement("img"), {
        className: "twitch-kit-emote",
        height: 28,
        loading: "lazy",
        decoding: "sync",
        referrerPolicy: "no-referrer",
    } as const);
    return template.cloneNode(false) as HTMLImageElement;
}

async function request(path: string, signal?: AbortSignal) {
    const response = await pageGlobal.fetch(`https://7tv.io/v3/${path}`, {
        credentials: "omit",
        signal: signal
            ? AbortSignal.any([signal, AbortSignal.timeout(10000)])
            : AbortSignal.timeout(10000),
    });
    if (!response.ok) throw new Error(`7TV: ${response.status}`);
    return response.json();
}

function index(set: any): Map<string, Emote> {
    const result = new Map<string, Emote>();
    for (const emote of Array.isArray(set?.emotes) ? set.emotes : []) {
        const host = emote?.data?.host;
        const file = Array.isArray(host?.files)
            ? host.files.find(
                  (file: { name?: string }) => file?.name === "2x.webp",
              )
            : null;
        const url =
            typeof host?.url === "string"
                ? host.url.replace(/^\/\//, "https://")
                : "";
        if (
            typeof emote?.name !== "string" ||
            !emote.name ||
            /\s/.test(emote.name) ||
            !/^https:\/\/cdn\.7tv\.app\/emote\/[a-z0-9]+$/i.test(url) ||
            !Number.isFinite(file?.width) ||
            !Number.isFinite(file.height) ||
            file.width <= 0 ||
            file.height <= 0
        )
            continue;
        result.set(emote.name, {
            src: `${url}/${file.name}`,
            width: Math.min(112, Math.round((28 * file.width) / file.height)),
            overlay: !!(emote.data.flags & 256),
        });
    }
    return result;
}

function render(span: HTMLElement): void {
    if (
        !emotes.size ||
        !span.isConnected ||
        span.childElementCount ||
        span.closest("a,button")
    )
        return;
    delete span.dataset.twitchKitEmotes;
    const text = span.textContent || "";
    let output: DocumentFragment | null = null;
    let cursor = 0;
    let previous: HTMLElement | null = null;
    for (const match of text.matchAll(/\S+/g)) {
        const emote = emotes.get(match[0]);
        if (!emote) continue;
        output ||= document.createDocumentFragment();
        const gap = text.slice(cursor, match.index);
        const img = emoteImage();
        img.alt = img.title = match[0];
        img.width = emote.width;
        img.src = emote.src;
        if (emote.overlay && previous && /^\s*$/.test(gap)) {
            if (previous.tagName === "IMG") {
                const stack = document.createElement("span");
                stack.className = "twitch-kit-emote-stack";
                stack.style.width = `${(previous as HTMLImageElement).width}px`;
                stack.title = previous.title;
                previous.removeAttribute("title");
                output.replaceChild(stack, previous);
                stack.append(previous);
                previous = stack;
            }
            img.classList.add("twitch-kit-emote-overlay");
            img.removeAttribute("title");
            previous.title += ` ${match[0]}`;
            previous.append(img);
        } else {
            output.append(gap, img);
            previous = img;
        }
        cursor = match.index + match[0].length;
    }
    if (!output) return;
    output.append(text.slice(cursor));
    span.dataset.twitchKitEmotes = text;
    span.replaceChildren(output);
}

function scan(node: Node): void {
    if (!(node instanceof Element) || !node.isConnected || !emotes.size) return;
    if (node.matches(TEXT)) render(node as HTMLElement);
    else node.querySelectorAll<HTMLElement>(TEXT).forEach(render);
}

function restore(container: Element | null): void {
    container
        ?.querySelectorAll<HTMLElement>("[data-twitch-kit-emotes]")
        .forEach((span) => {
            if (span.querySelector("img.twitch-kit-emote"))
                span.textContent = span.dataset.twitchKitEmotes!;
            delete span.dataset.twitchKitEmotes;
        });
}

async function load(id: string | null, signal: AbortSignal): Promise<void> {
    globals ||= request("emote-sets/global")
        .then(index)
        .catch(() => {
            globals = null;
            return new Map();
        });
    const channel = id
        ? request(`users/twitch/${id}`, signal)
              .then(async (connection) =>
                  index(
                      connection.emote_set ||
                          (connection.emote_set_id
                              ? await request(
                                    `emote-sets/${encodeURIComponent(connection.emote_set_id)}`,
                                    signal,
                                )
                              : null),
                  ),
              )
              .catch(() => new Map<string, Emote>())
        : Promise.resolve(new Map<string, Emote>());
    const [globalSet, channelSet] = await Promise.all([globals, channel]);
    if (signal.aborted) return;
    emotes = new Map([...globalSet, ...channelSet]);
    if (root) scan(root);
}

function onMutations(mutations: MutationRecord[]): void {
    for (const mutation of mutations) {
        const target =
            mutation.target.nodeType === 3
                ? mutation.target.parentElement
                : mutation.target;
        if (target instanceof HTMLElement && target.matches(TEXT))
            render(target);
        else for (const node of mutation.addedNodes) scan(node);
    }
}

export function updateSevenTV(): void {
    const next = CONFIG.seventv ? document.querySelector(CHAT) : null;
    let id: string | null = next ? "" : null;
    for (let node = getFiber(next); node; node = node.return ?? undefined) {
        if (/^\d+$/.test(node.memoizedProps?.channelID)) {
            id = String(node.memoizedProps.channelID);
            break;
        }
    }
    const moved = next !== root;
    if (moved) {
        observer?.disconnect();
        restore(root);
        root = next;
        if (root) {
            observer ||= new MutationObserver(onMutations);
            observer.observe(root, {
                childList: true,
                subtree: true,
                characterData: true,
            });
        }
    }
    if (id !== channelID) {
        controller?.abort();
        restore(root);
        emotes.clear();
        channelID = id;
        if (root) {
            controller = new AbortController();
            load(id, controller.signal);
        }
    } else if (moved && root) scan(root);
}

export function isSevenTVConnected(): boolean {
    return !CONFIG.seventv || !!root?.isConnected;
}
