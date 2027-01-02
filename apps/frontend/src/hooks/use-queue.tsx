import { useCallback, useEffect, useMemo, useSyncExternalStore } from "react";

import { apiErrorCode, respondToProspect, undoResponse } from "@flirtual/api-client";
import { getLikesSummaryQueryKey } from "@flirtual/api-client/react-query";
import { ItsAMatch } from "~/app/[locale]/(app)/(authenticated)/(onboarded)/discover/its-a-match";
import { OutOfLikesPasses } from "~/app/[locale]/(app)/(authenticated)/(onboarded)/discover/out-of-likes-passes";
import { preloadProfile } from "~/components/profile";
import { useNavigate } from "~/i18n";
import { log } from "~/log";
import type { ProspectKind, Queue, QueueResponse, ResponseSource } from "~/matchmaking";
import { prospectKinds } from "~/matchmaking";
import {
	conversationsKey,
	invalidate,
	likesYouKey,
	mutate,
	queryClient,
	queueFetcher,
	queueKey,
	relationshipKey,
	useMutation,
	useQuery,
	userKey,
} from "~/query";
import { urls } from "~/urls";
import { emptyArray } from "~/utilities";

import { useDialog } from "./use-dialog";
import { useToast } from "./use-toast";
import { useUnreadConversations } from "./use-unread-conversations";

export const invalidateQueue = (mode: ProspectKind = "love") => invalidate({ queryKey: queueKey(mode) });

export const invalidateQueues = () => Promise.all(prospectKinds.map(invalidateQueue));

// After an unmatch, from wherever: the match and its conversation, and the queues, which may
// offer the person again.
export const unmatched = (userId: string) => Promise.all([invalidateMatch(userId), invalidateQueues()]);

// Consecutive likes per mode. A module-level store rather than component
// state, because useQueue() mounts in several components that share one count.
const likeStreaks = new Map<ProspectKind, number>();
const likeStreakListeners = new Set<() => void>();

export function setLikeStreak(mode: ProspectKind, value: number) {
	likeStreaks.set(mode, value);
	likeStreakListeners.forEach((listener) => listener());
}

function useLikeStreak(mode: ProspectKind) {
	return useSyncExternalStore(
		(onChange) => {
			likeStreakListeners.add(onChange);
			return () => likeStreakListeners.delete(onChange);
		},
		() => likeStreaks.get(mode) ?? 0
	);
}

export function invalidateResponse(userId: string) {
	queryClient.removeQueries({ queryKey: likesYouKey() });
	return Promise.all([
		invalidate({ queryKey: relationshipKey(userId) }),
		invalidate({ queryKey: getLikesSummaryQueryKey() })
	]);
}

export function invalidateMatch(userId: string) {
	return Promise.all([
		invalidateResponse(userId),
		invalidate({ queryKey: userKey(userId) }),
		invalidate({ queryKey: conversationsKey() })
	]);
}

export function useQueue(mode: ProspectKind = "love", source: ResponseSource = mode) {
	if (!prospectKinds.includes(mode)) mode = "love";
	const { setUnreadConversations } = useUnreadConversations();
	const queryKey = useMemo(() => queueKey(mode), [mode]);
	const dialogs = useDialog();
	const toasts = useToast();
	const navigate = useNavigate();

	const likeStreak = useLikeStreak(mode);

	const queue = useQuery<QueueResponse, typeof queryKey>({
		queryKey,
		queryFn: queueFetcher,
		// The queue recomputes in the background; poll briefly while it's empty
		// and a recompute is pending.
		refetchInterval: (query) => {
			const data = query.state.data;
			return data && "pending" in data && data.pending && data.next.length === 0
				? 2000
				: false;
		}
	});

	const previous = "previous" in queue ? queue.previous ?? null : null;
	const next = "next" in queue ? queue.next : emptyArray;
	const canUndo = "can_undo" in queue ? queue.can_undo && !!previous : false;
	const notice = "notice" in queue ? queue.notice ?? null : null;
	const pending = "pending" in queue ? queue.pending : false;

	const error = "error" in queue ? queue.error : null;

	// Preload so undo doesn't suspend Queue.
	useEffect(() => {
		void Promise.all(
			[previous, ...next]
				.filter((userId): userId is string => !!userId)
				.map((userId) => preloadProfile(userId))
		);
	}, [previous, next]);

	const [current] = next;

	const forward = useCallback(() => mutate<Queue>(queryKey, (queue) => {
		if (!queue) return queue;

		// x ... y ... z
		// y <-- z ... ?
		const { next: [current, ...next] } = queue;
		if (!current) return queue;

		return {
			...queue,
			previous: current,
			next,
			can_undo: true,
		};
	}), [queryKey]);

	const backward = useCallback(() => mutate<Queue>(queryKey, (queue) => {
		if (!queue) return queue;

		// x ... y ... z
		// ? ... x --> y
		const { previous, next } = queue;

		return {
			...queue,
			previous: null,
			next: [previous, ...next].filter((id): id is string => !!id),
			can_undo: false,
		};
	}), [queryKey]);

	const remove = useCallback((userId: string, kind: ProspectKind = mode) => mutate<QueueResponse>(queueKey(kind), (queue) => {
		if (!queue || "error" in queue) return queue;

		return {
			...queue,
			next: queue.next.filter((id) => id !== userId),
		};
	}), [mode]);

	const removeAll = useCallback(async (userId: string) => {
		await Promise.all(prospectKinds.map((kind) => remove(userId, kind)));
	}, [remove]);

	const { mutate: respond, isPending: mutating } = useMutation<QueueResponse | undefined, {
		action: "like" | "pass" | "undo";
		userId: string;
	}>({
		mutationKey: queryKey,
		onMutate: ({ action, userId }) => {
			setTimeout(() => window.scrollTo({ top: 0, behavior: "smooth" }), 0);

			if (action !== "undo" && userId !== current)
				return removeAll(userId);

			return ({
				like: forward,
				pass: forward,
				undo: backward
			})[action]();
		},
		mutationFn: async ({
			action,
			userId
		}) => {
			log(action, { userId, mode, source });

			try {
				const { match, match_kind: matchKind, user_id: finalUserId, conversation_id: conversationId, queue } = action === "undo"
					? { match: false, match_kind: null, ...(await undoResponse({ path: { kind: mode } })).data }
					: (await respondToProspect({ path: { kind: mode }, body: { target_id: userId, type: action, source } })).data;

				void (match || action === "undo" ? invalidateMatch : invalidateResponse)(finalUserId);

				if (conversationId && action === "undo")
					// HACK: Talk.js doesn't send us an update event when we manually delete a conversation on un-match.
					setUnreadConversations((unreadConversations) => {
						return unreadConversations.filter(({ id }) => id !== conversationId);
					});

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

				// Keep the optimistic head so a mismatched next[0] from the server doesn't trigger a second
				// key change in AnimatePresence and orphan the previous Profile. Skip the profile we just acted
				// on, which a stale queue response can leave at the head.
				await queryClient.cancelQueries({ queryKey });
				queryClient.setQueryData<QueueResponse>(queryKey, (cache) => {
					if (action === "undo" || !cache || !("next" in cache) || !("next" in queue)) return queue;

					const head = cache.next.find((id) => id !== userId);
					if (!head) return queue;

					return {
						...queue,
						next: [head, ...queue.next.filter((id) => id !== head)],
					};
				});

				if (action === "like") setLikeStreak(mode, (likeStreaks.get(mode) ?? 0) + 1);
				else setLikeStreak(mode, 0);
			}
			catch (reason) {
				const code = apiErrorCode(reason);
				if (code === undefined) throw reason;

				if (code === "confirm_email" || code === "finish_profile") {
					if (source === "direct") void navigate(urls.discover(mode === "friend" ? "homies" : "dates"));
					return { error: code };
				}

				await invalidate({ queryKey });
				if (
					code === "already_responded"
					|| code === "already_undone"
					|| code === "nothing_to_undo"
					|| code === "blocked"
				) return;

				if (code !== "out_of_likes" && code !== "out_of_browses") throw reason;

				// The daily limits reset when the queue says they do.
				const queue = queryClient.getQueryData<QueueResponse>(queryKey);
				const resetAt = queue && "limits" in queue ? queue.limits?.reset_at : null;
				if (!resetAt) throw reason;

				const dialog = (
					<OutOfLikesPasses
						reset={async () => {
							await invalidate({ queryKey });
							dialogs.remove(dialog);
						}}
						mode={mode}
						resetAt={resetAt}
					/>
				);

				dialogs.add(dialog);
			}
		},
		onError: (reason) => {
			// The card has already moved on; bring back what the server has.
			void invalidateQueue(mode);
			void toasts.addError(reason);
		},
		onSettled: () => {
			const other = ({ love: "friend", friend: "love" } as const)[mode];
			if (prospectKinds.includes(other)) invalidateQueue(other);
		}
	});

	return {
		error,
		previous,
		next,
		canUndo,
		notice,
		pending,
		likeStreak,
		like: (userId: string = current!) => respond({ action: "like", userId }),
		pass: (userId: string = current!) => respond({ action: "pass", userId }),
		undo: () => respond({ action: "undo", userId: previous! }),
		invalidate: () => invalidateQueue(mode),
		mutating,
		forward,
		backward,
		remove,
		removeAll
	};
}
