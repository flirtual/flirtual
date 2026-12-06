import { ChevronLeft } from "lucide-react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";
import { withSuspense } from "with-suspense";

import { ButtonLink } from "~/components/button";
import { Chat } from "~/components/chat";
import { frame } from "~/components/chat/frame";
import { ChatSkeleton } from "~/components/chat/skeleton";
import { ConversationChatbox } from "~/components/conversation-chatbox";
import { InlineLink } from "~/components/inline-link";
import { ProfileDropdown } from "~/components/profile/dropdown";
import { UserAvatar } from "~/components/user-avatar";
import { talkjsAppId } from "~/const";
import { vrchat } from "~/features";
import { useBack } from "~/hooks/use-back";
import { useConversation } from "~/hooks/use-conversations";
import { useSession } from "~/hooks/use-session";
import { useUser } from "~/hooks/use-user";
import { urls } from "~/urls";

import { LeaveButton } from "./leave-button";
import { VRChatButton } from "./vrchat-button";

const headerClassName = "flex min-h-(--status-bar-height,0rem) w-full items-center bg-brand-gradient p-3 pl-[calc(0.75rem+var(--top-clearance-left,0rem))] pr-[calc(0.75rem+var(--top-clearance-right,0rem))] pt-[max(calc(var(--status-bar-inset-top,var(--safe-area-inset-top,0rem))+0.25rem),0.75rem)] full-bleed-x vision:bg-none split:h-16 split:pt-3 desktop:mt-0 desktop:rounded-t-xl desktop:android:mt-0";

const BackButton: FC = () => {
	const { t } = useTranslation();
	const back = useBack(urls.conversations.list());

	return (
		<button
			aria-label={t("back_to_matches")}
			className="mr-3 flex shrink-0 text-white-20 split:hidden desktop:hidden"
			type="button"
			onClick={back}
		>
			<ChevronLeft className="w-6" />
		</button>
	);
};

export const Conversation = withSuspense<{ id: string }>(({ id: conversationId }) => {
	const { user: me } = useSession();
	const { t } = useTranslation();

	const conversation = useConversation(conversationId);
	const user = useUser(conversation?.userId);
	const observed = conversation?.participants && !conversation.participants.includes(me.id);
	const other = useUser(observed ? conversation.participants?.find((id) => id !== conversation.userId) : undefined);

	if (!conversation || !user) {
		return (
			<div className="mt-0 h-fit w-full shrink-0 bg-brand-gradient vision:bg-none desktop:max-w-152 desktop:shrink desktop:rounded-2xl desktop:p-1 desktop:pt-0 desktop:shadow-brand-1">
				<div data-dark-backdrop className={twMerge(headerClassName, "min-h-16 justify-center")}>
					<span className="text-center font-montserrat text-2xl font-semibold text-white-20 desktop:font-extrabold">
						{t("chat_unavailable")}
					</span>
				</div>
				<div className="flex flex-col gap-8 bg-white-20 p-8 dark:bg-black-70 vision:bg-transparent desktop:rounded-xl desktop:shadow-brand-inset">
					<span className="font-nunito text-black-70 dark:text-white-20">
						{t("chat_unavailable_description")}
					</span>
					<ButtonLink className="desktop:hidden" href={urls.conversations.list()} size="sm">
						{t("back_to_matches")}
					</ButtonLink>
				</div>
			</div>
		);
	}

	return (
		<div className="mt-0 h-fit w-full shrink-0 bg-brand-gradient vision:bg-none desktop:max-w-152 desktop:shrink desktop:rounded-2xl desktop:p-1 desktop:pt-0 desktop:shadow-brand-1">
			<div data-dark-backdrop className={headerClassName}>
				<BackButton />
				<InlineLink
					className="flex items-center gap-4 hocus:no-underline"
					href={urls.profile(user)}
					state={{ conversationId }}
				>
					<UserAvatar
						className="mb-0.25 rounded-full data-fallback:bg-none"
						height={40}
						user={user}
						variant="icon"
						width={40}
					/>
					<span data-mask className="font-montserrat text-2xl font-semibold text-white-20 desktop:font-extrabold">
						{user.profile.display_name || t("unnamed_user")}
					</span>
				</InlineLink>
				<div className="ml-auto flex items-center gap-4 text-white-20">
					{(me.tags?.includes("moderator") || me.tags?.includes("admin")) && <ProfileDropdown userId={user.id} />}
					{user.tags?.includes("official")
						? (
								<LeaveButton conversationId={conversationId} userId={user.id} />
							)
						: vrchat && me.tags?.includes("debugger") && (
							<VRChatButton conversationId={conversationId} user={user} />
						)}
				</div>
			</div>
			{talkjsAppId
				? <ConversationChatbox conversationId={conversationId} kind={conversation.kind} participant={user} />
				: <Chat conversationId={conversationId} kind={conversation.kind} participants={other ? [user, other] : [user]} />}
		</div>
	);
}, {
	fallback: (
		<div className={twMerge("mt-0 w-full shrink-0 bg-brand-gradient vision:bg-none desktop:max-w-152 desktop:shrink desktop:rounded-2xl desktop:p-1 desktop:pt-0 desktop:shadow-brand-1", talkjsAppId ? "h-full" : "h-fit")}>
			<div data-dark-backdrop className={headerClassName}>
				<BackButton />
				<div className="size-10 animate-pulse rounded-full bg-white-20"></div>
				<div className="ml-4 h-6 w-32 animate-pulse rounded-sm bg-white-20"></div>
			</div>
			{talkjsAppId
				? <div className="h-full rounded-xl bg-white-20 shadow-brand-inset" />
				: (
						<div className={frame}>
							<ChatSkeleton />
						</div>
					)}
		</div>
	)
});
