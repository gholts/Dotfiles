import {
    BLOCKED_PROFILE_SCREEN_ATTR,
    HIDDEN_SUGGESTION_ATTR,
    PANEL_ID,
    POST_BUTTON_ATTR,
    STYLE_ID,
    SUGGESTION_ACTIONS_ATTR,
    SUGGESTION_BLOCK_ATTR,
    SUPPRESSED_NOTICE_ATTR,
    TOAST_ID,
} from "./constants";

export function injectStyles(): void {
    if (document.getElementById(STYLE_ID)) return;
    const style = document.createElement("style");
    style.id = STYLE_ID;
    style.textContent = `
            [${POST_BUTTON_ATTR}][data-state="busy"] { opacity: 0.45; }
            [${SUGGESTION_BLOCK_ATTR}] {
                width: 32px !important;
                min-width: 32px !important;
                padding-right: 0 !important;
                padding-left: 0 !important;
                margin-right: 8px !important;
                border-color: transparent !important;
                background-color: transparent !important;
            }
            [${SUGGESTION_BLOCK_ATTR}]:hover,
            [${SUGGESTION_BLOCK_ATTR}]:focus,
            [${SUGGESTION_BLOCK_ATTR}]:active {
                border-color: transparent !important;
                background-color: transparent !important;
            }
            [${SUGGESTION_BLOCK_ATTR}] svg {
                flex: 0 0 18px !important;
                width: 18px !important;
                height: 18px !important;
                color: rgb(113, 118, 123) !important;
                fill: currentColor !important;
            }
            [${SUGGESTION_BLOCK_ATTR}][data-state="busy"] { opacity: 0.45; }
            [${SUGGESTION_ACTIONS_ATTR}] {
                flex-direction: row !important;
                align-items: center !important;
            }
            [${HIDDEN_SUGGESTION_ATTR}] { display: none !important; }
            [${BLOCKED_PROFILE_SCREEN_ATTR}] { display: none !important; }
            [${SUPPRESSED_NOTICE_ATTR}] { display: none !important; }

            #${PANEL_ID} {
                display: flex;
                align-items: center;
                gap: 8px;
                min-width: 0;
                margin-left: auto;
                padding: 0;
                font: 15px/20px -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
            }
            #${PANEL_ID} .x-block-toolkit-status {
                min-width: 0;
                max-width: 260px;
                overflow: hidden;
                color: rgb(113, 118, 123);
                text-overflow: ellipsis;
                white-space: nowrap;
            }
            #${PANEL_ID} button {
                flex: 0 0 auto;
                height: 32px;
                min-height: 32px;
                padding: 0 16px;
                border: 0;
                border-radius: 9999px;
                background: rgb(244, 33, 46);
                color: white;
                font: inherit;
                font-weight: 700;
                cursor: pointer;
                white-space: nowrap;
            }
            #${PANEL_ID} button:hover { background: rgb(220, 30, 41); }
            #${PANEL_ID} button[data-running="true"] {
                background: rgb(83, 100, 113);
            }

            #${TOAST_ID} {
                position: fixed;
                left: 50%;
                bottom: 24px;
                transform: translateX(-50%);
                z-index: 2147483647;
                max-width: min(520px, calc(100vw - 32px));
                padding: 10px 16px;
                border-radius: 9999px;
                background: rgb(15, 20, 25);
                color: white;
                box-shadow: 0 6px 24px rgba(0, 0, 0, 0.3);
                font: 700 14px/1.35 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
                pointer-events: none;
            }

            @media (max-width: 700px) {
                #${PANEL_ID} .x-block-toolkit-status { display: none; }
                #${PANEL_ID} button { padding: 0 12px; }
            }
        `;
    (document.head || document.documentElement).appendChild(style);
}
