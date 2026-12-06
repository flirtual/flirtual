import { CheckCheck } from "lucide-react";
import { Fragment, Suspense, useEffect, useLayoutEffect, useState } from "react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { useInView } from "react-intersection-observer";
import { twMerge } from "tailwind-merge";

import { markTalkjsConversationsRead } from "@flirtual/api-client";
import { markConversationsReadMutation } from "@flirtual/api-client/react-query";
import { Button } from "~/components/button";
import { preloadChat } from "~/components/chat";
import { talkjsAppId } from "~/const";
import { useConversations } from "~/hooks/use-conversations";
import { useToast } from "~/hooks/use-toast";
import { useUnreadConversations } from "~/hooks/use-unread-conversations";
import { useMutation } from "~/query";

import { LikesYouButton } from "./likes-you-button";
import {
	ConversationListItem,
	ConversationListItemSkeleton
} from "./list-item";

export interface ConversationAsideProps {
	activeConversationId?: string;
}

export const ConversationAside: FC<ConversationAsideProps> = (props) => {
	const toasts = useToast();
	const { t } = useTranslation();

	const { activeConversationId } = props;

	const { data, invalidate, loadMore } = useConversations();
	const [loadMoreReference, loadMoreInView] = useInView();

	const { unreadConversations } = useUnreadConversations();
	const [markingRead, setMarkingRead] = useState(false);
	const { mutateAsync: markChatRead } = useMutation(markConversationsReadMutation());

	useEffect(() => {
		if (!talkjsAppId) preloadChat();
	}, []);

	useLayoutEffect(() => {
		if (!loadMoreInView) return;
		void loadMore();
	}, [loadMoreInView, loadMore]);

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
			<div data-dark-backdrop className="full-bleed-x flex min-h-(--status-bar-height,0rem) w-full items-center justify-center bg-black-70 p-4 pt-[max(calc(var(--status-bar-inset-top,var(--safe-area-inset-top,0rem))+0.5rem),1rem)] pr-[calc(1rem+var(--top-clearance-right,0rem))] pl-[calc(1rem+var(--top-clearance-left,0rem))] text-white-20 split:shrink-0 split:border-r split:border-r-black-70 desktop:static desktop:border-r-0 desktop:bg-transparent desktop:px-4 desktop:pt-4.5">
				<span className="font-montserrat text-2xl font-extrabold">{t("matches")}</span>
			</div>
			<div className="h-full split:flex split:min-h-0 split:flex-1 split:flex-col split:border-r split:border-r-black-90/10 dark:split:border-r-white-10/10 desktop:border-r-0 desktop:p-1 desktop:pt-0">
				<div
					className={twMerge(
						"flex h-full flex-col gap-4 p-4 vision:bg-transparent split:min-h-0 split:flex-1 split:overflow-y-auto split:native-nav:pb-[calc(1rem+var(--safe-area-inset-bottom,0rem))] desktop:rounded-xl desktop:bg-white-20 desktop:py-4 desktop:shadow-brand-inset dark:desktop:bg-black-70 desktop:android:pt-4",
						activeConversationId && "hidden split:flex desktop:flex"
					)}
				>
					<div className="flex flex-col gap-2">
						<LikesYouButton />
						{unreadConversations.length > 0 && (
							<Button
								Icon={CheckCheck}
								pending={markingRead}
								size="sm"
								onClick={async () => {
									setMarkingRead(true);
									const request: Promise<unknown> = talkjsAppId ? markTalkjsConversationsRead() : markChatRead({});
									await request
										.catch(toasts.addError)
										.finally(() => {
											setMarkingRead(false);
											invalidate();
										});
								}}
							>
								{t("mark_all_as_read")}
							</Button>
						)}
					</div>
					<div className="flex flex-col gap-2">
						{data.map(({ data: conversations, metadata }, dataIndex) => (
							<Fragment key={metadata.page}>
								{conversations.map((conversation, conversationIndex) => (
									<Suspense
										key={conversation.id}
										fallback={<ConversationListItemSkeleton />}
									>
										<ConversationListItem
											{...conversation}
											lastItem={
												dataIndex === data.length - 1
												&& conversationIndex === conversations.length - 1
											}
											active={activeConversationId === conversation.id}
										/>
									</Suspense>
								))}
							</Fragment>
						))}
					</div>
				</div>
				<div ref={loadMoreReference} />
			</div>
		</div>
	);
};
