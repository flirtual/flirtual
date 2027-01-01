import type { InfiniteData } from "@tanstack/react-query";
import { useCallback, useEffect, useMemo, useState } from "react";

import type { LikesAndPasses } from "@flirtual/api-client";
import { apiErrorCode, respondToProspect, unmatchUser } from "@flirtual/api-client";
import { getLikesSummaryQueryKey } from "@flirtual/api-client/react-query";
import { ItsAMatch } from "~/app/[locale]/(app)/(authenticated)/(onboarded)/discover/its-a-match";
import { preloadProfile } from "~/components/profile";
import { useNavigate } from "~/i18n";
import { log } from "~/log";
import type { LikesYouFilters, ProspectKind } from "~/matchmaking";
import {
	conversationsKey,
	invalidate,
	likesYouKey,
	mutate,
	relationshipKey,
	useMutation,
	userKey,
} from "~/query";
import { urls } from "~/urls";

import { useDialog } from "./use-dialog";
import { useLikesYou } from "./use-likes-you";
import type { LikesYouPage } from "./use-likes-you";
import { invalidateQueues } from "./use-queue";
import { useToast } from "./use-toast";

function invalidateResponse(userId: string) {
	return Promise.all([
		invalidate({ queryKey: relationshipKey(userId) }),
		invalidate({ queryKey: likesYouKey() }),
		invalidate({ queryKey: getLikesSummaryQueryKey() })
	]);
}

function invalidateMatch(userId: string) {
	return Promise.all([
		invalidateResponse(userId),
		invalidate({ queryKey: userKey(userId) }),
		invalidate({ queryKey: conversationsKey() })
	]);
}

export interface UseLikesQueueOptions {
	filters?: LikesYouFilters;
	initialUserId?: string;
}

export function useLikesQueue(mode: ProspectKind = "love", options: UseLikesQueueOptions = {}) {
	const { filters, initialUserId } = options;

	const dialogs = useDialog();
	const toasts = useToast();
	const navigate = useNavigate();

	const queryKey = useMemo(() => likesYouKey(filters), [filters]);
	const { data, loadMore, hasMore } = useLikesYou(filters);
	const profileIds = useMemo(
		() => data.flatMap((page) => page.results.map((item) => item.profile_id)),
		[data]
	);

	const [previous, setPrevious] = useState<LikesAndPasses | null>(null);

	const current = useMemo(() => {
		if (initialUserId && profileIds.includes(initialUserId))
			return initialUserId;
		return profileIds[0] ?? null;
	}, [profileIds, initialUserId]);

	const forward = useCallback((userId: string, action: "like" | "pass") => {
		if (action === "pass") {
			const item = data.flatMap((page) => page.results).find((entry) => entry.profile_id === userId);
			if (item) setPrevious(item);
		}
		else {
			setPrevious(null);
		}

		return mutate<InfiniteData<LikesYouPage>>(queryKey, (old) => {
			if (!old) return old;
			return {
				...old,
				pages: old.pages.map((page) => ({
					...page,
					results: page.results.filter((entry) => entry.profile_id !== userId)
				}))
			};
		});
	}, [queryKey, data]);

	const backward = useCallback(() => {
		if (!previous) return;
		const item = previous;
		setPrevious(null);

		return mutate<InfiniteData<LikesYouPage>>(queryKey, (old) => {
			if (!old || old.pages.length === 0) return old;
			const [firstPage, ...restPages] = old.pages;
			return {
				...old,
				pages: [
					{ ...firstPage, results: [item, ...firstPage.results] },
					...restPages
				]
			};
		});
	}, [queryKey, previous]);

	const currentIndex = current ? profileIds.indexOf(current) : -1;
	useEffect(() => {
		if (profileIds.length <= 3) void loadMore();
	}, [profileIds.length, loadMore]);

	useEffect(() => {
		if (!current && !hasMore) navigate(urls.likes);
	}, [current, hasMore, navigate]);

	useEffect(() => {
		if (currentIndex < 0) return;
		void Promise.all(
			profileIds.slice(currentIndex, currentIndex + 4).map((userId) => preloadProfile(userId))
		);
	}, [profileIds, currentIndex]);

	const { mutate: respond, isPending: mutating } = useMutation<void, {
		action: "like" | "pass" | "undo";
		userId: string;
		kind: ProspectKind;
	}>({
		mutationKey: ["likes-queue", mode],
		onMutate: ({ action, userId }) => {
			setTimeout(() => window.scrollTo({ top: 0, behavior: "smooth" }), 0);

			if (action === "undo") return backward();
			return forward(userId, action);
		},
		mutationFn: async ({ action, userId, kind }) => {
			log(action, { userId, kind, mode, source: "likes" });

			try {
				if (action === "undo") {
					await unmatchUser({ path: { user_id: userId } });
					void invalidateMatch(userId);
					return;
				}

				const { data: { match, match_kind: matchKind, conversation_id: conversationId } } = await respondToProspect({
					path: { kind },
					body: { target_id: userId, type: action, source: "likes" }
				});

				void (match ? invalidateMatch : invalidateResponse)(userId);

				if (match && conversationId) {
					const dialog = (
						<ItsAMatch
							conversationId={conversationId}
							kind={matchKind ?? "love"}
							userId={userId}
							onClose={() => dialogs.remove(dialog)}
						/>
					);

					dialogs.add(dialog);
				}
			}
			catch (reason) {
				if (apiErrorCode(reason) === "already_responded") return;
				throw reason;
			}
		},
		onError: (reason) => {
			// The card has already moved on; bring back what the server has.
			void invalidate({ queryKey });
			void toasts.addError(reason);
		},
		onSettled: () => {
			void invalidateQueues();
		}
	});

	return {
		previous,
		current,
		like: (kind: ProspectKind = mode, userId: string = current!) => respond({ action: "like", userId, kind }),
		pass: (kind: ProspectKind = mode, userId: string = current!) => respond({ action: "pass", userId, kind }),
		undo: (kind: ProspectKind = mode) => respond({ action: "undo", userId: previous!.profile_id, kind }),
		mutating
	};
}
