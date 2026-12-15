export function setBlockIcon(button: Element): void {
    const svg = button.querySelector("svg");
    if (!svg) return;
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.innerHTML =
        '<g><path d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20ZM4 12a8 8 0 0 1 12.9-6.31L5.69 16.9A7.96 7.96 0 0 1 4 12Zm8 8a7.96 7.96 0 0 1-4.9-1.69L18.31 7.1A8 8 0 0 1 12 20Z"></path></g>';
}

export function stripNativeIdentity(root: Element): void {
    for (const element of [
        root,
        ...root.querySelectorAll("[id], [data-testid]"),
    ]) {
        element.removeAttribute("id");
        element.removeAttribute("data-testid");
    }
    for (const element of [root, ...root.querySelectorAll("button")]) {
        element.removeAttribute("aria-describedby");
        element.removeAttribute("aria-expanded");
        element.removeAttribute("aria-haspopup");
    }
}
