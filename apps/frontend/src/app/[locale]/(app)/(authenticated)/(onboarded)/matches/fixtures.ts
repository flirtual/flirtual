import type { GetLikesSummaryResponse } from "@flirtual/api-client";
import type { Conversation } from "~/api/conversations";
import { person } from "~/fixtures/people";
import type { ProspectKind } from "~/matchmaking";

type Match = { person: string; kind: ProspectKind; minutesAgo: number; unread: boolean } & ({ from: "me" | "them"; text: string } | { from?: never });

const matches: Array<Match> = [
	{ person: "nova", kind: "love", minutesAgo: 4, unread: true, from: "them", text: "okay but the rainy city world was unreal" },
	{ person: "mika", kind: "love", minutesAgo: 38, unread: true },
	{ person: "dante", kind: "love", minutesAgo: 95, unread: true },
	{ person: "pip", kind: "friend", minutesAgo: 160, unread: true },
	{ person: "ivory", kind: "love", minutesAgo: 200, unread: true, from: "them", text: "haha deal, loser buys the drinks" },
	{ person: "violet", kind: "love", minutesAgo: 240, unread: true },
	{ person: "kit", kind: "friend", minutesAgo: 420, unread: true },
	{ person: "jade", kind: "love", minutesAgo: 610, unread: true },
	{ person: "frost", kind: "love", minutesAgo: 700, unread: false, from: "me", text: "same time tomorrow?" },
	{ person: "clover", kind: "love", minutesAgo: 1500, unread: true },
	{ person: "wisp", kind: "friend", minutesAgo: 1700, unread: true },
	{ person: "sable", kind: "love", minutesAgo: 1900, unread: false },
	{ person: "raven", kind: "friend", minutesAgo: 2700, unread: false, from: "me", text: "sent you the world link" },
	{ person: "theo", kind: "love", minutesAgo: 2900, unread: false },
	{ person: "maple", kind: "friend", minutesAgo: 3100, unread: false, from: "them", text: "that minigolf map was SO unfair" },
	{ person: "hazel", kind: "love", minutesAgo: 4300, unread: true },
	{ person: "ember", kind: "love", minutesAgo: 4500, unread: false },
	{ person: "rin", kind: "friend", minutesAgo: 5900, unread: false },
	{ person: "ash", kind: "love", minutesAgo: 6200, unread: false },
	{ person: "indigo", kind: "friend", minutesAgo: 7300, unread: false, from: "them", text: "brb headset is dying" },
	{ person: "haru", kind: "love", minutesAgo: 7600, unread: false }
];

// Newest first. A match nobody has written to yet has only its match message.
const all = matches.map((match): Conversation => {
	const { user: { id: userId } } = person(match.person);
	const createdAt = new Date(Date.now() - match.minutesAgo * 60_000).toISOString();

	return {
		id: userId,
		kind: match.kind,
		userId,
		isUnread: match.unread,
		createdAt,
		lastMessage: {
			id: userId,
			createdAt,
			...(match.from
				? { content: match.text, system: false, senderId: match.from === "them" ? userId : "me" }
				: { content: "", system: true, kind: "match", senderId: "" })
		}
	};
});

export const newMatches = all.filter(({ lastMessage }) => lastMessage?.kind === "match");
export const conversations = all.filter(({ lastMessage }) => lastMessage?.kind !== "match");

const likers = ["onyx", "lyra", "bun"].map(person);

export function likesSummary({ love, friend, premium }: { love: number; friend: number; premium: boolean }): GetLikesSummaryResponse {
	return {
		love,
		friend,
		thumbnails: likers.slice(0, love + friend).map(({ photo, blurredPhoto }) => premium ? photo : blurredPhoto)
	};
}
