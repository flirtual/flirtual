import { CheckCheck, Loader2 } from "lucide-react";
import { Fragment, Suspense, useEffect, useState } from "react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";

import { markConversationsReadMutation } from "@flirtual/api-client/react-query";
import { preloadChat } from "~/components/chat";
import { talkjsAppId } from "~/const";
import { useConversations, useLoadMore } from "~/hooks/use-conversations";
import { useToast } from "~/hooks/use-toast";
import { useUnreadConversations } from "~/hooks/use-unread-conversations";
import { conversationsKey, invalidate, useMutation } from "~/query";

import { ChatTransitionBar } from "./chat-transition";
import { LikesYouButton } from "./likes-you-button";
import {
	ConversationListItem,
	ConversationListItemSkeleton
} from "./list-item";
import { LoadFailed } from "./load-failed";
import { NewMatchesRow } from "./new-matches";
import { NoMatches } from "./no-matches";

export interface ConversationAsideProps {
	activeConversationId?: string;
}

export const ConversationAside: FC<ConversationAsideProps> = (props) => {
	const toasts = useToast();
	const { t } = useTranslation();

	const { activeConversationId } = props;
	const Bar = activeConversationId ? Fragment : ChatTransitionBar;

	const { unreadConversations } = useUnreadConversations();
	const [markingRead, setMarkingRead] = useState(false);
	const { mutateAsync: markRead } = useMutation(markConversationsReadMutation());

	useEffect(() => {
		if (!talkjsAppId) preloadChat();
	}, []);

	return (
		<div
			id="conversation-aside"
			className={twMerge(
				"flex w-full shrink-0 grow-0 flex-col split:h-full desktop:h-auto desktop:max-h-full desktop:w-96 desktop:rounded-2xl desktop:bg-brand-gradient desktop:shadow-brand-1",
				activeConversationId
					? "hidden split:flex desktop:flex"
					: "desktop:mx-auto desktop:w-full desktop:max-w-md"
			)}
		>
			<Bar>
				<div data-dark-backdrop className="relative full-bleed-x flex min-h-(--status-bar-height,0rem) w-full items-center justify-center bg-black-70 p-4 pt-[max(calc(var(--status-bar-inset-top,var(--safe-area-inset-top,0rem))+0.5rem),1rem)] pr-[calc(1rem+var(--top-clearance-right,0rem))] pl-[calc(1rem+var(--top-clearance-left,0rem))] text-white-20 split:shrink-0 split:border-r split:border-r-black-70 desktop:border-r-0 desktop:bg-transparent desktop:px-4 desktop:pt-4.5">
					<span className="font-montserrat text-2xl font-extrabold">{t("matches")}</span>
					{unreadConversations.length > 0 && (
						<button
							aria-label={t("mark_all_as_read")}
							className="absolute right-[calc(0.625rem+var(--top-clearance-right,0rem))] bottom-2.5 flex size-11 items-center justify-center rounded-full outline-none focus-visible:ring-2 focus-visible:ring-theme-1"
							disabled={markingRead}
							title={t("mark_all_as_read")}
							type="button"
							onClick={async () => {
								setMarkingRead(true);
								await markRead({})
									.catch(toasts.addError)
									.finally(() => {
										setMarkingRead(false);
										void invalidate({ queryKey: conversationsKey() });
									});
							}}
						>
							{markingRead
								? <Loader2 className="size-5.5 animate-spin" />
								: <CheckCheck className="size-5.5" />}
						</button>
					)}
				</div>
			</Bar>
			<div className="h-full split:flex split:min-h-0 split:flex-1 split:flex-col split:border-r split:border-r-black-90/10 dark:split:border-r-white-10/10 desktop:border-r-0 desktop:p-1 desktop:pt-0">
				<div
					className={twMerge(
						"flex h-full flex-col pb-4 vision:bg-transparent split:min-h-0 split:flex-1 split:overflow-y-auto split:native-nav:pb-[calc(1rem+var(--safe-area-inset-bottom,0rem))] desktop:overflow-y-auto desktop:rounded-xl desktop:bg-white-20 desktop:shadow-brand-inset dark:desktop:bg-black-70",
						activeConversationId && "hidden split:flex desktop:flex"
					)}
				>
					<Lists activeConversationId={activeConversationId} />
				</div>
			</div>
		</div>
	);
};

const Lists: FC<{ activeConversationId?: string }> = ({ activeConversationId }) => {
	const { t } = useTranslation();

	const matches = useConversations({ started: false });
	const started = useConversations({ started: true });
	const loadMoreReference = useLoadMore(started);

	const none = [matches, started].every(({ conversations, pending, failed, hasMore }) =>
		!pending && !failed && !hasMore && conversations.length === 0);

	if (none)
		return (
			<>
				<LikesYouButton />
				<NoMatches />
			</>
		);

	return (
		<>
			<NewMatchesRow activeConversationId={activeConversationId} matches={matches} />
			<LikesYouButton />
			<h2 className="shrink-0 px-4 py-3 font-montserrat text-lg leading-6 font-bold">{t("conversations")}</h2>
			{started.failed && <LoadFailed title={t("conversations_failed")} onRetry={started.retry} />}
			{started.pending && Array.from({ length: 5 }, (_, index) => <ConversationListItemSkeleton key={index} />)}
			{!started.pending && !started.failed && !started.hasMore && started.conversations.length === 0 && (
				<p className="px-4 text-pretty text-black-60 dark:text-white-40">{t("no_conversations")}</p>
			)}
			{started.conversations.map((conversation) => (
				<Suspense
					key={conversation.id}
					fallback={<ConversationListItemSkeleton />}
				>
					<ConversationListItem
						{...conversation}
						active={activeConversationId === conversation.id}
						morphs={!activeConversationId}
					/>
				</Suspense>
			))}
			{started.hasMore && <div className="h-px shrink-0" ref={loadMoreReference} />}
		</>
	);
};
