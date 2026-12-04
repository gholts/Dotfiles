export interface Fiber {
    return: Fiber | null;
    child: Fiber | null;
    sibling: Fiber | null;
    alternate: Fiber | null;
    stateNode: any;
    memoizedProps: any;
}

export function getFiber(
    element: Element | null | undefined,
): Fiber | undefined {
    const key = Object.keys(element || {}).find(
        (key) =>
            key.startsWith("__reactFiber$") ||
            key.startsWith("__reactInternalInstance$"),
    );
    let node: Fiber | undefined = key
        ? (element as unknown as Record<string, Fiber>)[key]
        : undefined;
    let top = node;
    while (top?.return) top = top.return;
    if (
        top?.stateNode?.current &&
        top.stateNode.current !== top &&
        node?.alternate
    )
        node = node.alternate;
    return node;
}
