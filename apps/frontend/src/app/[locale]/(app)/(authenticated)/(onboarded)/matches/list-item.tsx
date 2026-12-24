import { Check } from "lucide-react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";

import type { Conversation } from "~/api/conversations";
import { isKlipyMedia } from "~/api/embed";
import { Badge } from "~/components/badge";
import { customEmojis } from "~/components/chat/custom-emojis";
import { Image } from "~/components/image";
import { TimeRelative } from "~/components/time-relative";
import { UserAvatar } from "~/components/user-avatar";
import { useRelationship, useUser } from "~/hooks/use-user";
import { urls } from "~/urls";

import { ChatLink, ChatTransitionPart } from "./chat-transition";
import { KindIcon } from "./kind-icon";

export type ConversationListItemProps = {
	active?: boolean;
	// Whether opening it replaces the list, rather than showing beside it.
	morphs?: boolean;
} & Conversation;

function replaceEmojis(message: string) {
	return message.split(/(:\w+:)/g).map((part, index) => {
		return customEmojis[part]
			? (
					<Image
						// eslint-disable-next-line react/no-array-index-key
						key={index}
						alt={part}
						className="inline-block"
						height={24}
						src={customEmojis[part].url}
						width={24}
					/>
				)
			: part;
	});
}

export const ConversationListItem: FC<ConversationListItemProps> = (props) => {
	const {
		id,
		kind,
		active = false,
		morphs = false,
		userId,
		lastMessage,
		isUnread,
	} = props;
	const { t } = useTranslation();

	const user = useUser(userId);
	const relationship = useRelationship(userId);
	if (!user || !relationship?.matched) return null;

	const preview = (content: string) => isKlipyMedia(content.trim()) ? t("gif") : content;

	const official = user.tags?.includes("official");
	const unread = isUnread && !active;
	const morphing = morphs ? id : undefined;

	return (
		<ChatTransitionPart conversationId={morphing} part="surface">
			<ChatLink
				className={twMerge(
					"flex h-19 w-full shrink-0 items-center gap-3.5 border-b border-black-90/10 px-4 outline-none last:border-transparent focus-visible:ring-2 focus-visible:ring-theme-1 focus-visible:ring-inset dark:border-white-10/15 dark:last:border-transparent",
					active
						? "bg-linear-to-r from-theme-1/25 to-theme-2/25"
						: "hover:bg-black-90/5 dark:hover:bg-white-10/5"
				)}
				aria-current={active ? "page" : undefined}
				href={urls.conversations.of(id)}
			>
				<div className="relative shrink-0">
					<ChatTransitionPart conversationId={morphing} part="avatar">
						<UserAvatar
							className={twMerge(
								"size-14 rounded-full",
								!official && "mask-[radial-gradient(circle_at_3rem_3rem,transparent_0.75rem,black_0.78125rem)]"
							)}
							height={56}
							user={user}
							variant="thumb"
							width={56}
						/>
					</ChatTransitionPart>
					{!official && <KindIcon className="-right-1 -bottom-1" kind={kind} />}
				</div>
				<div className="flex min-w-0 grow flex-col gap-0.5">
					<div className="flex items-baseline gap-3">
						<div className="flex min-w-0 grow items-center gap-2">
							<ChatTransitionPart conversationId={morphing} part="name">
								<span data-mask className="truncate font-montserrat text-[1.0625rem] leading-5.5 font-semibold">
									{user.profile.display_name || t("unnamed_user")}
								</span>
							</ChatTransitionPart>
							{official && (
								<Badge small className="gap-1 py-0.5 shadow-none">
									<Check className="size-3" strokeWidth={3} />
									{t("official")}
								</Badge>
							)}
						</div>
						{lastMessage && (
							<TimeRelative
								elementProps={{ className: "shrink-0 text-[0.8125rem] text-black-50 dark:text-white-50" }}
								value={lastMessage.createdAt}
							/>
						)}
					</div>
					<div className="flex items-center gap-3">
						<span
							data-mask
							className={twMerge(
								"min-w-0 grow truncate leading-5.5 text-black-60 dark:text-white-40",
								unread && "font-bold"
							)}
						>
							{lastMessage && lastMessage.kind !== "match"
								? replaceEmojis((lastMessage.senderId !== userId && !lastMessage.system)
										? t("last_message_from_you", { message: preview(lastMessage.content) })
										: preview(lastMessage.content))
								: t("talkjs_match_message")}
						</span>
						{unread && <div className="size-3 shrink-0 rounded-full bg-theme-2" />}
					</div>
				</div>
			</ChatLink>
		</ChatTransitionPart>
	);
};

export const ConversationListItemSkeleton: FC = () => (
	<div className="flex h-19 w-full shrink-0 items-center gap-3.5 border-b border-black-90/10 px-4 last:border-transparent dark:border-white-10/15 dark:last:border-transparent">
		<div className="size-14 shrink-0 animate-pulse rounded-full bg-white-40 dark:bg-black-60 vision:bg-white-20/50" />
		<div className="flex grow flex-col gap-2.5">
			<div className="flex justify-between gap-3">
				<div className="h-4 w-1/3 animate-pulse rounded-md bg-white-40 dark:bg-black-60 vision:bg-white-20/50" />
				<div className="h-3 w-1/5 animate-pulse rounded-md bg-white-40 dark:bg-black-60 vision:bg-white-20/50" />
			</div>
			<div className="h-3.5 w-2/3 animate-pulse rounded-md bg-white-40 dark:bg-black-60 vision:bg-white-20/50" />
		</div>
	</div>
);
