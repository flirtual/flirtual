import { Search } from "lucide-react";
import { Suspense } from "react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";

import type { Conversation } from "~/api/conversations";
import { Link } from "~/components/link";
import * as ScrollRow from "~/components/scroll-row";
import { UserAvatar } from "~/components/user-avatar";
import type { useConversations } from "~/hooks/use-conversations";
import { useLoadMore } from "~/hooks/use-conversations";
import { useRelationship, useUser } from "~/hooks/use-user";
import { urls } from "~/urls";

import { ChatLink, ChatTransitionPart } from "./chat-transition";
import { KindIcon } from "./kind-icon";
import { LoadFailed } from "./load-failed";

// As many as fit across a phone.
const rowFits = 4;

// Centred on the photos rather than their names, and only for a mouse: touch swipes the row.
const arrow = "top-10.5 pointer-coarse:hidden";

const MatchFace: FC<{ active: boolean; morphs: boolean } & Conversation> = ({ id, kind, userId, isUnread, active, morphs }) => {
	const { t } = useTranslation();
	const user = useUser(userId);
	const relationship = useRelationship(userId);
	if (!user || !relationship?.matched) return null;

	const unopened = isUnread && !active;
	const morphing = morphs ? id : undefined;

	return (
		<ChatTransitionPart conversationId={morphing} part="surface">
			<ChatLink
				aria-current={active ? "page" : undefined}
				className="flex w-18 flex-col items-center gap-1.5 rounded-lg outline-offset-4 outline-theme-1 focus-visible:outline-2"
				href={urls.conversations.of(id)}
			>
				<div className="relative size-18">
					<div className="size-full mask-[radial-gradient(circle_at_3.875rem_3.875rem,transparent_0.75rem,black_0.78125rem)]">
						{unopened && (
							<div className={twMerge(
								"absolute inset-0 rounded-full mask-[radial-gradient(closest-side,transparent_calc(100%-3.5px),black_calc(100%-3px))]",
								kind === "love" ? "bg-brand-gradient" : "bg-brand-gradient-green"
							)}
							/>
						)}
						<ChatTransitionPart conversationId={morphing} part="avatar">
							<UserAvatar
								className="absolute inset-1.25 size-15.5 rounded-full"
								height={62}
								user={user}
								variant="thumb"
								width={62}
							/>
						</ChatTransitionPart>
					</div>
					<KindIcon className="-right-0.5 -bottom-0.5" kind={kind} />
				</div>
				<ChatTransitionPart conversationId={morphing} part="name">
					<span
						data-mask
						className={twMerge("max-w-full truncate text-[0.8125rem] leading-4.5", unopened && "font-bold", active && "text-theme-2")}
					>
						{user.profile.display_name || t("unnamed_user")}
					</span>
				</ChatTransitionPart>
			</ChatLink>
		</ChatTransitionPart>
	);
};

const MatchFaceSkeleton: FC = () => (
	<div className="flex w-18 flex-col items-center gap-1.5">
		<div className="flex size-18 items-center justify-center">
			<div className="size-15.5 animate-pulse rounded-full bg-white-40 dark:bg-black-60 vision:bg-white-20/50" />
		</div>
		<div className="my-0.75 h-3 w-12 animate-pulse rounded-md bg-white-40 dark:bg-black-60 vision:bg-white-20/50" />
	</div>
);

export const NewMatchesRow: FC<{
	activeConversationId?: string;
	matches: ReturnType<typeof useConversations>;
}> = ({ activeConversationId, matches }) => {
	const { t } = useTranslation();
	const { conversations, pending, failed, hasMore, retry } = matches;
	const loadMoreReference = useLoadMore(matches);

	if (!pending && !failed && !hasMore && conversations.length === 0) return null;

	const faces = pending ? rowFits : conversations.length;
	const browses = !pending && !hasMore && faces < rowFits;

	return (
		<section className="shrink-0 pt-1.5 pb-2.5">
			<h2 className="px-4 pt-2.5 pb-1.5 font-montserrat text-lg leading-6 font-bold">{t("new_matches")}</h2>
			{failed
				? <LoadFailed title={t("new_matches_failed")} onRetry={retry} />
				: (
						<ScrollRow.Root count={faces + (browses ? 1 : 0)}>
							<ScrollRow.Items className="py-1.5">
								{pending
									? Array.from({ length: rowFits }, (_, index) => (
											<ScrollRow.Item key={index} index={index}><MatchFaceSkeleton /></ScrollRow.Item>
										))
									: conversations.map((conversation, index) => (
											<ScrollRow.Item key={conversation.id} className="empty:hidden" index={index}>
												<Suspense fallback={<MatchFaceSkeleton />}>
													<MatchFace {...conversation} active={activeConversationId === conversation.id} morphs={!activeConversationId} />
												</Suspense>
											</ScrollRow.Item>
										))}
								{browses && (
									<ScrollRow.Item className="split:hidden" index={faces}>
										<Link
											className="flex w-18 flex-col items-center gap-1.5 rounded-lg outline-offset-4 outline-theme-1 focus-visible:outline-2"
											href={urls.discover("dates")}
										>
											<span className="flex size-18 items-center justify-center">
												<span className="flex size-15.5 items-center justify-center rounded-full border-2 border-dashed border-black-90/30 dark:border-white-10/40">
													<Search className="size-6" />
												</span>
											</span>
											<span className="text-[0.8125rem] leading-4.5">{t("browse")}</span>
										</Link>
									</ScrollRow.Item>
								)}
								{hasMore && <div className="w-px shrink-0" ref={loadMoreReference} />}
							</ScrollRow.Items>
							<ScrollRow.Previous className={arrow} label={t("previous_matches")} />
							<ScrollRow.Next className={arrow} label={t("next_matches")} />
						</ScrollRow.Root>
					)}
		</section>
	);
};
