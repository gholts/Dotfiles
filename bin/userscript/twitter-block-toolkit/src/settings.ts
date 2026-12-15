import { PROTECT_FOLLOWED_KEY } from "./constants";

export const settings = {
    protectFollowed: GM_getValue(PROTECT_FOLLOWED_KEY, true),
};

let menuId: number | string | null = null;

export function unregisterMenu(): void {
    if (menuId !== null) GM_unregisterMenuCommand(menuId);
    menuId = null;
}

export function registerMenu(onChange: () => void): void {
    unregisterMenu();
    menuId = GM_registerMenuCommand(
        `Protect followed accounts: ${settings.protectFollowed ? "On" : "Off"}`,
        () => {
            settings.protectFollowed = !settings.protectFollowed;
            GM_setValue(PROTECT_FOLLOWED_KEY, settings.protectFollowed);
            registerMenu(onChange);
            onChange();
        },
    );
}
