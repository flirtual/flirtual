import { useDialKit } from "dialkit";
import { useEffect } from "react";
import type { FC } from "react";

import type { GetLikesSummaryResponse } from "@flirtual/api-client";
import { getLikesSummaryOptions } from "@flirtual/api-client/react-query";
import type { Conversation, ConversationList } from "~/api/conversations";
import { panel, select, unchanged } from "~/components/debug/controls";
import { holdData, holdQuery, replaceQuery } from "~/components/debug/hold-query";
import { holdPeople } from "~/fixtures/people";
import { conversationKey } from "~/hooks/use-conversations";
import type { ConversationFilters } from "~/hooks/use-conversations";
import { useOptionalSession } from "~/hooks/use-session";
import { conversationsKey, relationshipKey } from "~/query";

import { chatTransitionStyles, setChatTransition } from "./chat-transition";
import type { ChatTransitionStyle } from "./chat-transition";
import * as fixtures from "./fixtures";

const conversationCounts: Record<string, number> = { None: 0, One: 1, Many: fixtures.conversations.length };
const matchCounts: Record<string, number> = { None: 0, One: 1, Many: fixtures.newMatches.length };
const likeCounts: Record<string, { love: number; friend: number }> = {
	None: { love: 0, friend: 0 },
	One: { love: 1, friend: 0 },
	"99+": { love: 140, friend: 112 }
};

function holdConversations(filters: ConversationFilters, data: Array<Conversation>) {
	const releases = [
		holdPeople(),
		...data.flatMap(({ id, kind, userId }) => [
			holdData(relationshipKey(userId), { blocked: false, matched: true, type: "like", kind, conversation_id: id, prefers_my_gender: true }),
			// There is no chat behind it, so opening one shows it as unavailable.
			holdData(conversationKey(id), null)
		]),
		replaceQuery<{ pages: Array<ConversationList>; pageParams: Array<unknown> }>(conversationsKey(filters), {
			pages: [{ data, metadata: {} }],
			pageParams: [undefined]
		})
	];
	return () => releases.forEach((release) => release());
}

const MatchesPanel: FC = () => {
	const premium = !!useOptionalSession()?.user.premium;
	const { newMatches, conversations, likes, openingChat: { style, duration } } = useDialKit("Matches", {
		newMatches: select(...Object.keys(matchCounts)),
		conversations: select(...Object.keys(conversationCounts)),
		likes: select(...Object.keys(likeCounts)),
		openingChat: {
			style: { type: "select" as const, options: [...chatTransitionStyles, "Off"], default: chatTransitionStyles[0] },
			duration: [350, 100, 2000, 50]
		}
	}, panel("matches"));

	useEffect(() => setChatTransition({ style: style as ChatTransitionStyle, duration }), [style, duration]);

	useEffect(() => {
		if (newMatches === unchanged) return;
		const data = fixtures.newMatches.slice(0, matchCounts[newMatches]);

		return holdConversations({ started: false }, data);
	}, [newMatches]);

	useEffect(() => {
		if (conversations === unchanged) return;
		const data = fixtures.conversations.slice(0, conversationCounts[conversations]);

		return holdConversations({ started: true }, data);
	}, [conversations]);

	useEffect(() => {
		const { queryKey } = getLikesSummaryOptions();
		const counts = likeCounts[likes];
		if (counts) return replaceQuery(queryKey, fixtures.likesSummary({ ...counts, premium }));
		if (!premium) return;

		// Only the API can blur a photo, so the other way round, Free keeps a Premium account's clear ones.
		return holdQuery<GetLikesSummaryResponse>(queryKey, (summary) => ({
			...summary,
			thumbnails: summary.thumbnails?.map((url) => url.replace(/\/blur$/, "/icon"))
		}));
	}, [likes, premium]);

	return null;
};

export default MatchesPanel;
