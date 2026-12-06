import { useSuspenseInfiniteQuery } from "@tanstack/react-query";
import type { UseQueryOptions } from "@tanstack/react-query";

import {
	getConversation,
	getTalkjsConversation,
	listConversations,
	listTalkjsConversations
} from "@flirtual/api-client";
import type { Conversation as ChatConversation, TalkjsConversation } from "@flirtual/api-client";
import { getConversationQueryKey, getTalkjsConversationQueryKey } from "@flirtual/api-client/react-query";
import type { Conversation, ConversationList } from "~/api/conversations";
import { talkjsAppId } from "~/const";
import { conversationsKey, invalidate, queryClient, useInfiniteQuery, useQuery } from "~/query";

const pageSize = 10;

// A conversation of the built-in chat's or TalkJS's, in the shape the matches list takes.
function fromChat(conversation: ChatConversation | TalkjsConversation): Conversation {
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

async function listTalkjs({ pageParam, signal }: { pageParam: string; signal: AbortSignal }): Promise<ConversationList> {
	const { data } = await listTalkjsConversations({ query: { cursor: pageParam }, signal });

	return {
		data: data.results.map(fromChat),
		metadata: { next: data.next ?? undefined }
	};
}

async function listChatConversations({ pageParam, signal }: { pageParam: string; signal: AbortSignal }): Promise<ConversationList> {
	const offset = Number(pageParam ?? 0);
	const { data } = await listConversations({ query: { limit: pageSize, offset }, signal });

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
		queryFn: talkjsAppId ? listTalkjs : listChatConversations,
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

// The conversation, or null when the viewer can't read it.
export function conversationKey(conversationId: string) {
	return talkjsAppId
		? getTalkjsConversationQueryKey({ path: { id: conversationId } })
		: getConversationQueryKey({ path: { id: conversationId } });
}

function conversationOptions(conversationId: string): UseQueryOptions<Conversation | null> {
	const get = talkjsAppId ? getTalkjsConversation : getConversation;

	return {
		queryKey: conversationKey(conversationId),
		queryFn: async ({ signal }: { signal: AbortSignal }) => {
			const { data, response } = await get({ path: { id: conversationId }, signal, throwOnError: false });
			if (response?.status === 404) return null;
			if (!data) throw new Error(`Conversation ${conversationId} failed to load (${response?.status ?? "no response"})`);
			return fromChat(data);
		}
	};
}

export function useConversation(conversationId: string) {
	return useQuery(conversationOptions(conversationId));
}
