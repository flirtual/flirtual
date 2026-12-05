import { useSuspenseInfiniteQuery } from "@tanstack/react-query";
import type { UseQueryOptions } from "@tanstack/react-query";

import { Conversation } from "~/api/conversations";
import type { ConversationList } from "~/api/conversations";
import { talkjsAppId } from "~/const";
import { getConversationQueryKey } from "~/generated/api/@tanstack/react-query.gen";
import { getConversation, listConversations } from "~/generated/api/sdk.gen";
import type { Conversation as ChatConversation } from "~/generated/api/types.gen";
import { conversationKey, conversationsKey, invalidate, queryClient, useInfiniteQuery, useQuery } from "~/query";

const pageSize = 10;

// The built-in chat's conversation, in the shape the matches list shares with TalkJS.
function fromChat(conversation: ChatConversation): Conversation {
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

async function listChatConversations({ pageParam, signal }: { pageParam: string; signal: AbortSignal }): Promise<ConversationList> {
	const offset = Number(pageParam ?? 0);
	const { data } = await listConversations({ query: { limit: pageSize, offset }, signal, throwOnError: true });

	return {
		data: data.results.map(fromChat),
		metadata: {
			page: offset / pageSize,
			next: data.has_more ? String(offset + pageSize) : undefined
		}
	};
}

export function preloadConversations() {
	const queryKey = conversationsKey();

	if (queryClient.getQueryState(queryKey)) return;

	return queryClient.prefetchInfiniteQuery(conversationsOptions());
}

function conversationsOptions() {
	return {
		queryKey: conversationsKey(),
		queryFn: talkjsAppId
			? ({ pageParam, signal }: { pageParam: string; signal: AbortSignal }) => Conversation.list(pageParam, { signal })
			: listChatConversations,
		initialPageParam: undefined as unknown as string,
		getNextPageParam: ({ metadata: { next } }: ConversationList) => next,
		getPreviousPageParam: ({ metadata: { previous } }: ConversationList) => previous
	};
}

export function useConversations() {
	const { data: { pages }, fetchNextPage } = useSuspenseInfiniteQuery(conversationsOptions(), queryClient);

	return {
		data: pages,
		loadMore: fetchNextPage,
		invalidate: () => invalidate({ queryKey: conversationsKey() })
	};
}

export function useHasConversations({ enabled = true }: { enabled?: boolean } = {}) {
	const { data } = useInfiniteQuery({ ...conversationsOptions(), enabled });
	return !!data?.pages[0]?.data.length;
}

// The built-in chat's conversation, or null when the viewer can't read it.
export const chatConversationKey = (conversationId: string) => getConversationQueryKey({ path: { id: conversationId } });

function chatConversationOptions(conversationId: string): UseQueryOptions<Conversation | null> {
	return {
		queryKey: chatConversationKey(conversationId),
		queryFn: async ({ signal }: { signal: AbortSignal }) => {
			const { data, response } = await getConversation({ path: { id: conversationId }, signal, throwOnError: false });
			if (response?.status === 404) return null;
			if (!data) throw new Error(`Conversation ${conversationId} failed to load (${response?.status ?? "no response"})`);
			return fromChat(data);
		}
	};
}

export function useConversation(conversationId: string) {
	const options: UseQueryOptions<Conversation | null> = talkjsAppId
		? { queryKey: conversationKey(conversationId), queryFn: ({ signal }) => Conversation.get(conversationId, { signal }) }
		: chatConversationOptions(conversationId);

	return useQuery(options);
}
