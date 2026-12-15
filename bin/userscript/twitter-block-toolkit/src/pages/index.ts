import { communityMembers } from "./community-members";
import { connectPeople } from "./connect-people";
import { listMembers } from "./list-members";
import { people } from "./people";
import { sidebar } from "./sidebar";
import { timeline } from "./timeline";
import type { Page } from "./types";

export const pages: Page[] = [
    timeline,
    sidebar,
    connectPeople,
    people,
    listMembers,
    communityMembers,
];
