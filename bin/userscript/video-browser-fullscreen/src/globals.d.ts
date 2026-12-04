declare function exportFunction<T extends Function>(fn: T, scope: object): T;

interface Window {
    wrappedJSObject?: Window & typeof globalThis;
}

interface Document {
    readonly webkitFullscreenElement?: Element | null;
    webkitExitFullscreen?: () => unknown;
    webkitCancelFullScreen?: () => unknown;
}

interface HTMLMediaElement {
    readonly controlsList: DOMTokenList;
}
