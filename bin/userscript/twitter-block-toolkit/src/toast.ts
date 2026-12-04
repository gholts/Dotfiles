import { TOAST_ID } from "./constants";
import { instance, pageWindow } from "./state";

export let toastTimer = 0;

export function showToast(message: string, durationMs = 3500): void {
    if (instance.disposed) return;
    document.getElementById(TOAST_ID)?.remove();
    pageWindow.clearTimeout(toastTimer);

    const toast = document.createElement("div");
    toast.id = TOAST_ID;
    toast.setAttribute("role", "status");
    toast.textContent = message;
    document.body.appendChild(toast);
    toastTimer = pageWindow.setTimeout(() => toast.remove(), durationMs);
}
