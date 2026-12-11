import { consumeFullscreenPermission } from "./activation";
import { isVideo, isVideoRelated, shadowRoots } from "./dom";
import { pageWindow } from "./env";
import { forceInlinePlayback, observeRoot } from "./inline";
import { nativeFullscreenGetters } from "./native";
import type { StyledElement } from "./styles";
import {
    active,
    enterViewportFullscreen,
    exitViewportFullscreen,
} from "./viewport";

type Prototype = object | null | undefined;

function copyFunctionShape(wrapper: Function, original: Function): void {
    try {
        Object.defineProperty(wrapper, "name", {
            configurable: true,
            value: original.name,
        });
        Object.defineProperty(wrapper, "length", {
            configurable: true,
            value: original.length,
        });
        Object.defineProperty(wrapper, "toString", {
            configurable: true,
            value: original.toString.bind(original),
        });
    } catch {}
}

function patchMethod(
    prototype: Prototype,
    name: string,
    makeWrapper: (original: Function) => Function,
    targetScope: object | null = null,
): void {
    if (!prototype) return;

    const descriptor = Object.getOwnPropertyDescriptor(prototype, name);
    if (!descriptor || typeof descriptor.value !== "function") return;

    const original: Function = descriptor.value;
    const wrapper = targetScope
        ? exportFunction(makeWrapper(original), targetScope)
        : makeWrapper(original);
    copyFunctionShape(wrapper, original);

    try {
        Object.defineProperty(prototype, name, {
            ...descriptor,
            value: wrapper,
        });
    } catch {}
}

function virtualFullscreenElementFor(root: Node): Element | null {
    let element: Element | null = active?.target || null;

    while (element) {
        const elementRoot = element.getRootNode?.();
        if (elementRoot === root) return element;
        if (
            typeof ShadowRoot !== "function" ||
            !(elementRoot instanceof ShadowRoot)
        ) {
            return null;
        }
        element = elementRoot.host;
    }
    return null;
}

function patchFullscreenGetter(
    prototype: Prototype,
    name: string,
    recordNative = false,
    targetScope: object | null = null,
): void {
    if (!prototype) return;

    const descriptor = Object.getOwnPropertyDescriptor(prototype, name);
    if (!descriptor || typeof descriptor.get !== "function") return;

    const originalGet = descriptor.get;
    if (recordNative) nativeFullscreenGetters.push(originalGet);

    const get = function (this: unknown) {
        const nativeValue = originalGet.call(this);
        if (nativeValue) return nativeValue;
        if (this === document) {
            return virtualFullscreenElementFor(document);
        }
        if (typeof ShadowRoot === "function" && this instanceof ShadowRoot) {
            return virtualFullscreenElementFor(this);
        }
        return null;
    };

    try {
        Object.defineProperty(prototype, name, {
            ...descriptor,
            get: targetScope ? exportFunction(get, targetScope) : get,
        });
    } catch {}
}

function patchFullscreenBooleanGetter(
    prototype: Prototype,
    name: string,
): void {
    if (!prototype) return;

    const descriptor = Object.getOwnPropertyDescriptor(prototype, name);
    if (!descriptor || typeof descriptor.get !== "function") return;

    const originalGet = descriptor.get;
    try {
        Object.defineProperty(prototype, name, {
            ...descriptor,
            get(this: unknown) {
                return Boolean(
                    originalGet.call(this) || (this === document && active),
                );
            },
        });
    } catch {}
}

function patchVideoStateGetter(
    prototype: Prototype,
    name: string,
    virtualValue: unknown,
): void {
    if (!prototype) return;

    const descriptor = Object.getOwnPropertyDescriptor(prototype, name);
    if (!descriptor || typeof descriptor.get !== "function") return;

    const originalGet = descriptor.get;
    try {
        Object.defineProperty(prototype, name, {
            ...descriptor,
            get(this: unknown) {
                if (active?.target === this) {
                    return virtualValue;
                }
                return originalGet.call(this);
            },
        });
    } catch {}
}

function installFullscreenRequestPatch(
    prototype: Prototype,
    name: string,
    targetScope: object | null = null,
): void {
    patchMethod(
        prototype,
        name,
        (original) =>
            function (this: StyledElement) {
                if (active?.target === this) {
                    return window.Promise.resolve();
                }
                if (!isVideoRelated(this)) {
                    return original.apply(this, arguments);
                }
                if (!consumeFullscreenPermission()) {
                    return window.Promise.reject(
                        new window.TypeError(
                            "Fullscreen requires permission and user activation.",
                        ),
                    );
                }
                if (enterViewportFullscreen(this)) {
                    return window.Promise.resolve();
                }
                return window.Promise.reject(
                    new window.TypeError("Fullscreen target is not connected."),
                );
            },
        targetScope,
    );
}

function installFullscreenExitPatch(
    prototype: Prototype,
    name: string,
    targetScope: object | null = null,
): void {
    patchMethod(
        prototype,
        name,
        (original) =>
            function (this: unknown) {
                if (active && this === document) {
                    exitViewportFullscreen();
                    return window.Promise.resolve();
                }
                return original.apply(this, arguments);
            },
        targetScope,
    );
}

function installVideoVoidMethodPatch(
    prototype: Prototype,
    name: string,
    action: (video: HTMLVideoElement, args: IArguments) => unknown,
): void {
    patchMethod(
        prototype,
        name,
        (original) =>
            function (this: HTMLVideoElement) {
                if (action(this, arguments)) return undefined;
                return original.apply(this, arguments);
            },
    );
}

export function installFullscreenPatches(): void {
    installFullscreenRequestPatch(Element.prototype, "requestFullscreen");
    installFullscreenRequestPatch(Element.prototype, "webkitRequestFullscreen");
    installFullscreenRequestPatch(Element.prototype, "webkitRequestFullScreen");
    installFullscreenExitPatch(Document.prototype, "exitFullscreen");
    installFullscreenExitPatch(Document.prototype, "webkitExitFullscreen");
    installFullscreenExitPatch(Document.prototype, "webkitCancelFullScreen");

    patchFullscreenGetter(Document.prototype, "fullscreenElement", true);
    patchFullscreenGetter(Document.prototype, "webkitFullscreenElement", true);
    patchFullscreenGetter(
        Document.prototype,
        "webkitCurrentFullScreenElement",
        true,
    );
    patchFullscreenGetter(
        typeof ShadowRoot === "function" ? ShadowRoot.prototype : null,
        "fullscreenElement",
    );
    patchFullscreenBooleanGetter(Document.prototype, "webkitIsFullScreen");
    patchFullscreenBooleanGetter(Document.prototype, "fullscreen");

    if (pageWindow) {
        installFullscreenRequestPatch(
            pageWindow.Element?.prototype,
            "requestFullscreen",
            pageWindow,
        );
        installFullscreenExitPatch(
            pageWindow.Document?.prototype,
            "exitFullscreen",
            pageWindow,
        );
        patchFullscreenGetter(
            pageWindow.Document?.prototype,
            "fullscreenElement",
            false,
            pageWindow,
        );
        patchFullscreenGetter(
            pageWindow.ShadowRoot?.prototype,
            "fullscreenElement",
            false,
            pageWindow,
        );
    }

    const videoPrototype =
        typeof HTMLVideoElement === "function"
            ? HTMLVideoElement.prototype
            : null;

    patchVideoStateGetter(videoPrototype, "webkitDisplayingFullscreen", true);
    patchVideoStateGetter(
        videoPrototype,
        "webkitPresentationMode",
        "fullscreen",
    );

    for (const name of ["webkitEnterFullscreen", "webkitEnterFullScreen"]) {
        installVideoVoidMethodPatch(
            videoPrototype,
            name,
            (video) =>
                !consumeFullscreenPermission() ||
                enterViewportFullscreen(video),
        );
    }

    for (const name of ["webkitExitFullscreen", "webkitExitFullScreen"]) {
        installVideoVoidMethodPatch(videoPrototype, name, (video) => {
            if (active?.target !== video) return false;
            return exitViewportFullscreen();
        });
    }

    patchMethod(
        videoPrototype,
        "webkitSetPresentationMode",
        (original) =>
            function (this: HTMLVideoElement, mode: unknown) {
                if (mode === "fullscreen") {
                    if (consumeFullscreenPermission()) {
                        enterViewportFullscreen(this);
                    }
                    return undefined;
                }
                if (mode === "inline" && active?.target === this) {
                    exitViewportFullscreen();
                    return undefined;
                }
                return original.apply(this, arguments);
            },
    );

    patchMethod(
        typeof HTMLMediaElement === "function"
            ? HTMLMediaElement.prototype
            : null,
        "play",
        (original) =>
            function (this: HTMLMediaElement) {
                if (isVideo(this)) forceInlinePlayback(this);
                return original.apply(this, arguments);
            },
    );
}

export function patchAttachShadow(): void {
    patchMethod(
        typeof Element === "function" ? Element.prototype : null,
        "attachShadow",
        (original) =>
            function (this: Element) {
                const shadowRoot = original.apply(this, arguments);
                shadowRoots.set(this, shadowRoot);
                observeRoot(shadowRoot);
                return shadowRoot;
            },
    );
}
