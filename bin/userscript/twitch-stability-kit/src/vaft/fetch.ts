import { adPage, postTwitchWorkerMessage } from "./page";

export function hookFetch(): void {
    const realFetch = adPage.fetch;
    adPage.realFetch = realFetch;
    adPage.fetch = function (
        this: unknown,
        url: RequestInfo | URL,
        init?: RequestInit,
    ): Promise<Response> {
        if (
            typeof url === "string" &&
            /^https:\/\/gql\.twitch\.tv\/gql(?:[?#]|$)/.test(url)
        ) {
            const headers = new Headers(init?.headers);
            let deviceId = headers.get("X-Device-Id");
            if (typeof deviceId !== "string") {
                deviceId = headers.get("Device-ID");
            }
            if (typeof deviceId === "string" && GQLDeviceID != deviceId) {
                GQLDeviceID = deviceId;
                postTwitchWorkerMessage("UpdateDeviceId", GQLDeviceID);
            }
            if (
                headers.has("Client-Version") &&
                headers.get("Client-Version") !== ClientVersion
            ) {
                postTwitchWorkerMessage(
                    "UpdateClientVersion",
                    (ClientVersion = headers.get("Client-Version")),
                );
            }
            if (
                headers.has("Client-Session-Id") &&
                headers.get("Client-Session-Id") !== ClientSession
            ) {
                postTwitchWorkerMessage(
                    "UpdateClientSession",
                    (ClientSession = headers.get("Client-Session-Id")),
                );
            }
            if (
                headers.has("Client-Integrity") &&
                headers.get("Client-Integrity") !== ClientIntegrityHeader
            ) {
                postTwitchWorkerMessage(
                    "UpdateClientIntegrityHeader",
                    (ClientIntegrityHeader = headers.get("Client-Integrity")),
                );
            }
            if (
                headers.has("Authorization") &&
                headers.get("Authorization") !== AuthorizationHeader
            ) {
                postTwitchWorkerMessage(
                    "UpdateAuthorizationHeader",
                    (AuthorizationHeader = headers.get("Authorization")),
                );
            }
            if (
                init &&
                typeof init.body === "string" &&
                init.body.includes("PlaybackAccessToken") &&
                init.body.includes("picture-by-picture")
            ) {
                init.body = "";
            }
            if (
                ForceAccessTokenPlayerType &&
                typeof init?.body === "string" &&
                init.body.includes("PlaybackAccessToken")
            ) {
                let replacedPlayerType = "";
                let newBody;
                try {
                    newBody = JSON.parse(init.body);
                } catch {
                    return realFetch.apply(
                        this,
                        arguments as unknown as Parameters<typeof fetch>,
                    );
                }
                for (const entry of Array.isArray(newBody)
                    ? newBody
                    : [newBody]) {
                    if (
                        entry?.variables?.playerType &&
                        entry.variables.playerType !==
                            ForceAccessTokenPlayerType
                    ) {
                        replacedPlayerType = entry.variables.playerType;
                        entry.variables.playerType = ForceAccessTokenPlayerType;
                    }
                }
                if (replacedPlayerType) {
                    console.log(
                        `Replaced '${replacedPlayerType}' player type with '${ForceAccessTokenPlayerType}' player type`,
                    );
                    init.body = JSON.stringify(newBody);
                }
            }
        }
        return realFetch.apply(
            this,
            arguments as unknown as Parameters<typeof fetch>,
        );
    };
}
