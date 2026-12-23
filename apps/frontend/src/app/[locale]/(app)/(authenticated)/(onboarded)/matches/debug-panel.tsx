import { useDialKit } from "dialkit";
import { useEffect } from "react";
import type { FC } from "react";

import type { GetLikesSummaryResponse } from "@flirtual/api-client";
import { getLikesSummaryOptions } from "@flirtual/api-client/react-query";
import type { ConversationList } from "~/api/conversations";
import { panel, select, unchanged } from "~/components/debug/controls";
import { holdData, holdQuery, replaceQuery } from "~/components/debug/hold-query";
import { holdPeople } from "~/fixtures/people";
import { conversationKey } from "~/hooks/use-conversations";
import { useOptionalSession } from "~/hooks/use-session";
import { conversationsKey, relationshipKey } from "~/query";

import * as fixtures from "./fixtures";

const conversationCounts: Record<string, number> = { None: 0, One: 1, Many: fixtures.conversations.length };
const likeCounts: Record<string, { love: number; friend: number }> = {
	None: { love: 0, friend: 0 },
	One: { love: 1, friend: 0 },
	"99+": { love: 140, friend: 112 }
};

const MatchesPanel: FC = () => {
	const premium = !!useOptionalSession()?.user.premium;
	const { conversations, likes } = useDialKit("Matches", {
		conversations: select(...Object.keys(conversationCounts)),
		likes: select(...Object.keys(likeCounts))
	}, panel("matches"));

	useEffect(() => {
		if (conversations === unchanged) return;
		const data = fixtures.conversations.slice(0, conversationCounts[conversations]);

		const releases = [
			holdPeople(),
			...data.flatMap(({ id, kind, userId }) => [
				holdData(relationshipKey(userId), { blocked: false, matched: true, type: "like", kind, conversation_id: id, prefers_my_gender: true }),
				// There is no chat behind it, so opening one shows it as unavailable.
				holdData(conversationKey(id), null)
			]),
			replaceQuery<{ pages: Array<ConversationList>; pageParams: Array<unknown> }>(conversationsKey(), {
				pages: [{ data, metadata: {} }],
				pageParams: [undefined]
			})
		];
		return () => releases.forEach((release) => release());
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
