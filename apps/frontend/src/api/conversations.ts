import type { ProspectKind } from "~/matchmaking";

import type { CreatedAtModel, CursorPaginate } from "./common";

export type Message = {
	id: string;
	content: string;
	system: boolean;
	kind?: "match";
	senderId: string;
} & CreatedAtModel;

export type Conversation = {
	id: string;
	kind: ProspectKind;
	lastMessage?: Message;
	isUnread: boolean;
	userId: string;
	participants?: Array<string>;
} & CreatedAtModel;

export type ConversationList = CursorPaginate<Conversation>;
