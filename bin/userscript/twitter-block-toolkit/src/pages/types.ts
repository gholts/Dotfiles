export interface BulkSurface {
    root: Element;
    header: Element;
    scroller: () => Element | null;
    noun: "members" | "followers";
    source: "List" | "Community";
    confirm: string;
}

export interface Page {
    match(path: string): boolean;
    posts?(): Iterable<Element>;
    rows?(): Iterable<Element>;
    hideBlockedRows?: boolean;
    bulk?(): BulkSurface | null;
}
