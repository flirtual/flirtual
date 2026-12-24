import type { InfiniteData, UseQueryOptions } from "@tanstack/react-query";
import { useLayoutEffect } from "react";
import { useInView } from "react-intersection-observer";

import type { Conversation as ConversationSummary } from "@flirtual/api-client";
import { getConversation, listConversations } from "@flirtual/api-client";
import { getConversationQueryKey } from "@flirtual/api-client/react-query";
import type { Conversation, ConversationList } from "~/api/conversations";
import { conversationsKey, queryClient, useInfiniteQuery, useQuery } from "~/query";

// A conversation in the shape the matches list takes.
function fromSummary(conversation: ConversationSummary): Conversation {
	const message = conversation.last_message;

	return {
		id: conversation.id,
		kind: conversation.kind,
		userId: conversation.user_id ?? "",
		participants: conversation.participant_ids,
		isUnread: conversation.unread,
		createdAt: conversation.created_at,
		lastMessage: message
			? {
					id: message.id,
					content: message.masked_text ?? "",
					system: message.system,
					kind: message.kind ?? undefined,
					senderId: message.sender_id ?? "",
					createdAt: message.created_at
				}
			: undefined
	};
}

// Matches no one has written to yet, or the conversations someone has.
export interface ConversationFilters { started: boolean }

function conversationsOptions(filters: ConversationFilters) {
	return {
		queryKey: conversationsKey(filters),
		queryFn: async ({ pageParam, signal }: { pageParam: string; signal: AbortSignal }): Promise<ConversationList> => {
			const { data } = await listConversations({ query: { ...filters, cursor: pageParam }, signal });

			return {
				data: data.results.map(fromSummary),
				metadata: { next: data.next ?? undefined }
			};
		},
		initialPageParam: undefined as unknown as string,
		getNextPageParam: ({ metadata: { next } }: ConversationList) => next,
		// Whoever shows a list says when it failed.
		throwOnError: false
	};
}

export function preloadConversations() {
	return Promise.all([{ started: false }, { started: true }]
		// Links preload on hover, so a list that failed waits for its "Try again".
		.filter((filters) => (queryClient.getQueryState(conversationsKey(filters))?.status ?? "pending") === "pending")
		.map((filters) => queryClient.prefetchInfiniteQuery(conversationsOptions(filters))));
}

export function useConversations(filters: ConversationFilters) {
	const { data, isPending, isError, refetch, fetchNextPage, hasNextPage } = useInfiniteQuery(conversationsOptions(filters));

	return {
		conversations: data?.pages.flatMap((page) => page.data) ?? [],
		pages: data?.pages.length ?? 0,
		pending: isPending,
		failed: isError && !data,
		retry: () => void refetch(),
		loadMore: fetchNextPage,
		hasMore: hasNextPage
	};
}

// For an element at the end of a list, which loads the next page while in view. A page can come
// back empty with more after it, so it goes by how many have loaded.
export function useLoadMore({ hasMore, loadMore, pages }: Pick<ReturnType<typeof useConversations>, "hasMore" | "loadMore" | "pages">) {
	const [reference, inView] = useInView();

	useLayoutEffect(() => {
		if (inView && hasMore) void loadMore();
	}, [inView, hasMore, loadMore, pages]);

	return reference;
}

export function useHasConversations({ enabled = true }: { enabled?: boolean } = {}) {
	const matches = useInfiniteQuery({ ...conversationsOptions({ started: false }), enabled });
	const conversations = useInfiniteQuery({ ...conversationsOptions({ started: true }), enabled });

	return [matches, conversations].some(({ data, hasNextPage }) => hasNextPage || !!data?.pages[0]?.data.length);
}

// The conversation, or null when the viewer can't read it.
export function conversationKey(conversationId: string) {
	return getConversationQueryKey({ path: { conversation_id: conversationId } });
}

// The conversation as a loaded list has it, so opening it from there waits for nothing.
function listedConversation(conversationId: string) {
	for (const { queryKey, state } of queryClient.getQueryCache().findAll({ queryKey: conversationsKey() })) {
		const conversation = queryClient.getQueryData<InfiniteData<ConversationList>>(queryKey)?.pages.flatMap(({ data }) => data).find(({ id }) => id === conversationId);
		if (conversation) return { conversation, updatedAt: state.dataUpdatedAt };
	}
}

function conversationOptions(conversationId: string): UseQueryOptions<Conversation | null> {
	return {
		queryKey: conversationKey(conversationId),
		initialData: () => listedConversation(conversationId)?.conversation,
		initialDataUpdatedAt: () => listedConversation(conversationId)?.updatedAt,
		queryFn: async ({ signal }: { signal: AbortSignal }) => {
			const { data, response } = await getConversation({ path: { conversation_id: conversationId }, signal, throwOnError: false });
			if (response?.status === 404) return null;
			if (!data) throw new Error(`Conversation ${conversationId} failed to load (${response?.status ?? "no response"})`);
			return fromSummary(data);
		}
	};
}

export function useConversation(conversationId: string) {
	return useQuery(conversationOptions(conversationId));
}
