import { useSuspenseInfiniteQuery } from "@tanstack/react-query";
import type { UseQueryOptions } from "@tanstack/react-query";

import type { Conversation as ConversationSummary } from "@flirtual/api-client";
import { getConversation, listConversations } from "@flirtual/api-client";
import { getConversationQueryKey } from "@flirtual/api-client/react-query";
import type { Conversation, ConversationList } from "~/api/conversations";
import { conversationsKey, invalidate, queryClient, useInfiniteQuery, useQuery } from "~/query";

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

async function list({ pageParam, signal }: { pageParam: string; signal: AbortSignal }): Promise<ConversationList> {
	const { data } = await listConversations({ query: { cursor: pageParam }, signal });

	return {
		data: data.results.map(fromSummary),
		metadata: { next: data.next ?? undefined }
	};
}

export function preloadConversations() {
	const queryKey = conversationsKey();

	if (queryClient.getQueryData(queryKey)) return;

	return queryClient.prefetchInfiniteQuery(conversationsOptions());
}

function conversationsOptions() {
	return {
		queryKey: conversationsKey(),
		queryFn: list,
		initialPageParam: undefined as unknown as string,
		getNextPageParam: ({ metadata: { next } }: ConversationList) => next,
		getPreviousPageParam: ({ metadata: { previous } }: ConversationList) => previous
	};
}

export function useConversations() {
	const { data: { pages }, fetchNextPage, hasNextPage } = useSuspenseInfiniteQuery(conversationsOptions(), queryClient);

	return {
		data: pages,
		loadMore: fetchNextPage,
		hasMore: hasNextPage,
		invalidate: () => invalidate({ queryKey: conversationsKey() })
	};
}

export function useHasConversations({ enabled = true }: { enabled?: boolean } = {}) {
	const { data } = useInfiniteQuery({ ...conversationsOptions(), enabled });
	return !!data?.pages[0]?.data.length;
}

// The conversation, or null when the viewer can't read it.
export function conversationKey(conversationId: string) {
	return getConversationQueryKey({ path: { conversation_id: conversationId } });
}

function conversationOptions(conversationId: string): UseQueryOptions<Conversation | null> {
	return {
		queryKey: conversationKey(conversationId),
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
