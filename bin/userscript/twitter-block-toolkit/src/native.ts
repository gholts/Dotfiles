import { pageWindow } from "./state";

interface Fiber {
    stateNode: unknown;
    memoizedProps: { store?: Partial<Store> } | null;
    return: Fiber | null;
}

interface Store {
    dispatch(action: unknown): unknown;
}

interface PostMenu {
    _handleBlock(): void;
    context?: { viewerUserId?: string };
    props: {
        tweet: {
            user: { id_str: string; screen_name?: string; following?: boolean };
        };
    };
}

interface UserActions {
    namespace: "users";
    block(userId: string): unknown;
}

interface ModuleLoader {
    c: Record<string, { exports?: unknown }>;
}

const CHUNKS = "webpackChunk_twitter_responsive_web";

let userActions: UserActions | null = null;

function* fibersAbove(element: Element): Generator<Fiber> {
    const key = Object.keys(element).find((name) =>
        name.startsWith("__reactFiber$"),
    );
    let fiber = key
        ? (element as unknown as Record<string, Fiber | null>)[key]
        : null;
    while (fiber) {
        yield fiber;
        fiber = fiber.return;
    }
}

function isPostMenu(value: unknown): value is PostMenu {
    const menu = value as Partial<PostMenu> | null;
    return (
        typeof menu?._handleBlock === "function" &&
        Boolean(menu.props?.tweet?.user?.id_str)
    );
}

export function findPostMenu(caret: Element): PostMenu | null {
    for (const { stateNode } of fibersAbove(caret)) {
        if (isPostMenu(stateNode)) return stateNode;
    }
    return null;
}

export function isOwnPost(caret: Element): boolean {
    const menu = findPostMenu(caret);
    if (!menu) return false;
    return menu.context?.viewerUserId === menu.props.tweet.user.id_str;
}

function findStore(element: Element): Store | null {
    for (const { memoizedProps } of fibersAbove(element)) {
        const store = memoizedProps?.store;
        if (typeof store?.dispatch === "function") return store as Store;
    }
    return null;
}

function isUserActions(value: unknown): value is UserActions {
    const actions = value as Partial<UserActions> | null;
    return (
        actions?.namespace === "users" && typeof actions.block === "function"
    );
}

function searchModules(load: ModuleLoader): UserActions | null {
    for (const { exports } of Object.values(load.c)) {
        if (!exports || typeof exports !== "object") continue;
        for (const name of Object.keys(exports)) {
            try {
                const value = (exports as Record<string, unknown>)[name];
                if (isUserActions(value)) return value;
            } catch {}
        }
    }
    return null;
}

function findUserActions(): UserActions | null {
    if (userActions) return userActions;
    const chunks = (pageWindow as unknown as Record<string, unknown[]>)[CHUNKS];
    chunks?.push([
        [`x-block-toolkit-${Date.now()}`],
        {},
        (load: ModuleLoader) => {
            userActions = searchModules(load);
        },
    ]);
    return userActions;
}

export async function blockThroughStore(
    element: Element,
    userId: string,
): Promise<boolean> {
    try {
        const store = findStore(element);
        const actions = store && findUserActions();
        if (!actions) return false;
        await store.dispatch(actions.block(userId));
        return true;
    } catch (error) {
        console.warn("[XBlockToolkit] Native block failed", error);
        return false;
    }
}
