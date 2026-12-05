import { useSuspenseQuery } from "@tanstack/react-query";
import {
	Check,
	ChevronDown,
	ChevronRight,
	ExternalLink,
	MessagesSquare,
	ShieldCheck
} from "lucide-react";
import type {
	ComponentProps,
	FC
} from "react";
import {
	Suspense,
	useMemo,
	useState
} from "react";
import { useTranslation } from "react-i18next";
import { entries, groupBy, prop, sortBy } from "remeda";
import { twMerge } from "tailwind-merge";
import { withSuspense } from "with-suspense";

import { listReports, reviewReport, reviewReportsAgainst } from "@flirtual/api-client";
import type { ListReportsData, Report } from "@flirtual/api-client";
import { observeConversationMutation } from "@flirtual/api-client/react-query";
import { Conversation } from "~/api/conversations";
import { byId, reportReasonsOptions } from "~/api/data";
import { Chat } from "~/components/chat";
import { ConversationChatbox } from "~/components/conversation-chatbox";
import { DateTimeRelative } from "~/components/datetime-relative";
import { Dialog, DialogContent } from "~/components/dialog/dialog";
import { Image } from "~/components/image";
import { InlineLink } from "~/components/inline-link";
import { Link } from "~/components/link";
import { ProfileDropdown } from "~/components/profile/dropdown";
import { TimeRelative } from "~/components/time-relative";
import { Tooltip, TooltipContent, TooltipTrigger } from "~/components/tooltip";
import { talkjsAppId } from "~/const";
import { useOptionalSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useUser } from "~/hooks/use-user";
import { useLocale } from "~/i18n";
import { invalidate, useMutation, useQuery } from "~/query";
import { urls } from "~/urls";
import { newConversationId } from "~/utilities";

interface ProfileReportViewProps {
	targetId?: string;
	reports: Array<Report>;
	filtered?: boolean;
	order: "asc" | "desc";
}

type ListReportOptions = NonNullable<ListReportsData["query"]>;

const reportsKey = (options: ListReportOptions) => ["reports", options] as const;

function useReports(options: ListReportOptions = {}): Array<Report> {
	return useQuery({
		queryKey: reportsKey(options),
		queryFn: async ({ queryKey: [, query] }) => (await listReports({ query })).data.results,
		placeholderData: [],
		staleTime: 0,
		meta: {
			cacheTime: 0
		}
	});
}

export const UserDisplayName: FC<{ userId?: string } & ComponentProps<"span">> = withSuspense(({ userId = "", ...props }) => {
	const user = useUser(userId);

	return (
		<span {...props}>
			{user ? user.profile.displayName || user.slug : "Deleted user"}
		</span>
	);
}, {
	fallback: ({ className, userId, ...props }) => (
		<span {...props} className={twMerge("animate-pulse", className)}>
			{userId}
		</span>
	)
});

const UserShadowban: FC<{ userId?: string }> = withSuspense(({ userId = "" }) => {
	const user = useUser(userId);
	if (!user) return null;

	if (user.indefShadowbannedAt) {
		return (
			<span className="font-bold text-red-600">
				Indefinitely shadowbanned
			</span>
		);
	}

	if (user.warnShadowbannedAt) {
		return (
			<span className="font-bold text-red-600">Shadowbanned until acknowledged</span>
		);
	}

	if (user.autoShadowbannedAt) {
		return (
			<span className="font-bold text-red-600">Shadowbanned</span>
		);
	}
});

const ObservedChat: FC<{ conversationId: string; userIds: [string, string] }> = withSuspense(({ conversationId, userIds: [userId, targetId] }) => {
	const user = useUser(userId);
	const target = useUser(targetId);
	if (!user || !target) return null;

	return <Chat conversationId={conversationId} participants={[user, target]} />;
});

const ProfileReportView: React.FC<ProfileReportViewProps> = ({
	targetId,
	reports,
	filtered,
	order
}) => {
	const [collapsed, setCollapsed] = useState(!filtered && reports.length >= 2);
	const [observedConversation, setObservedConversation] = useState<
		{ id: string; userIds: [string, string] } | null
	>(null);
	const toasts = useToast();
	const session = useOptionalSession();
	const { t } = useTranslation();
	const [locale] = useLocale();
	const { data: reportReasons } = useSuspenseQuery({ ...reportReasonsOptions({ locale }), select: byId });

	const CollapseIcon = collapsed ? ChevronRight : ChevronDown;

	const activeReports = reports.filter((report) => !report.reviewed_at);

	const { mutateAsync: clearAll } = useMutation({
		mutationFn: async () => (await reviewReportsAgainst({ body: { target_id: targetId! } })).data,
		onSuccess: (count) =>
			toasts.add(t("cleared_count_reports", { count })),
		onError: toasts.addError,
		onSettled: () => invalidate({ queryKey: ["reports"] })
	});

	const { mutateAsync: observeChat } = useMutation(observeConversationMutation());

	const { mutateAsync: clear } = useMutation({
		mutationFn: (reportId: string) => reviewReport({ path: { id: reportId } }),
		onSuccess: () => toasts.add(t("cleared_single_report")),
		onError: toasts.addError,
		onSettled: () => invalidate({ queryKey: ["reports"] })
	});

	return (
		<>
			{observedConversation && (
				<Dialog
					open
					onOpenChange={(open) => {
						if (open) return;
						setObservedConversation(null);
					}}
				>
					<DialogContent className="rounded-2xl">
						{talkjsAppId
							? <ConversationChatbox conversationId={observedConversation.id} />
							: <ObservedChat conversationId={observedConversation.id} userIds={observedConversation.userIds} />}
					</DialogContent>
				</Dialog>
			)}
			<div className="flex flex-col gap-2">
				<div className="flex flex-col">
					<div className="flex items-center justify-between gap-4 desktop:justify-start">
						<button
							className="flex h-fit items-center gap-4 text-left"
							type="button"
							onClick={() => setCollapsed((collapsed) => !collapsed)}
						>
							<CollapseIcon className="size-6" />
							<UserDisplayName
								className="max-w-44 truncate font-montserrat text-xl font-semibold select-text"
								userId={targetId}
							/>
						</button>
						{targetId && (
							<div className="flex gap-4">
								<Tooltip>
									<TooltipTrigger asChild>
										<Link href={urls.profile(targetId)}>
											<ExternalLink className="size-6" />
										</Link>
									</TooltipTrigger>
									<TooltipContent>View profile</TooltipContent>
								</Tooltip>
								<Tooltip>
									<TooltipTrigger asChild>
										<button
											className="h-fit"
											type="button"
											onClick={() => clearAll()}
										>
											<ShieldCheck className="size-6 text-green-600" />
										</button>
									</TooltipTrigger>
									<TooltipContent>Clear reports</TooltipContent>
								</Tooltip>
								<Suspense>
									<ProfileDropdown userId={targetId} />
								</Suspense>
							</div>
						)}
					</div>
					<div className="flex items-baseline justify-between gap-4 pl-10 desktop:justify-start">
						<span className="text-black-50 dark:text-white-50">
							{activeReports.length}
							{" "}
							active
							{reports.length - activeReports.length
								? `, ${reports.length - activeReports.length} cleared`
								: ""}
							{" "}
							reports
						</span>
						<UserShadowban userId={targetId} />
					</div>
				</div>
				<div className="flex flex-col pl-10">
					{collapsed
						? (
								<button
									className="flex flex-col"
									type="button"
									onClick={() => setCollapsed(false)}
								>
									{entries(groupBy(activeReports, (report) => report.reason_id))
										.sort()
										.map(([reasonId, reports]) => {
											return (
												<div key={reasonId} className="flex gap-2">
													<span>{`${reports.length}x`}</span>
													<span>{reportReasons[reasonId]?.name || reasonId}</span>
												</div>
											);
										})}
								</button>
							)
						: (
								<div className="flex flex-col gap-2">
									{sortBy(reports, [prop("created_at"), order]).map((report) => (
										<div
											key={report.id}
											className={twMerge(
												"flex flex-col gap-2 rounded-xl bg-white-30 p-4 dark:bg-black-80",
												report.reviewed_at && "brightness-75"
											)}
										>
											<div className="flex justify-between gap-4">
												<div className="flex flex-col">
													<span
														suppressHydrationWarning
														className="text-xs text-black-50 first-letter:capitalize dark:text-white-50"
													>
														<TimeRelative value={report.created_at} />
														{" "}
														<DateTimeRelative value={report.created_at} />
													</span>
													<span className="text-lg font-semibold">
														{reportReasons[report.reason_id]?.name || report.reason_id}
													</span>
													<div className="flex items-baseline gap-1">
														Reporter:
														<InlineLink
															href={
																report.user_id
																	? urls.profile(report.user_id)
																	: urls.moderation.queue()
															}
															className="select-children"
														>
															<UserDisplayName userId={report.user_id ?? undefined} />
														</InlineLink>
													</div>
												</div>
												{!report.reviewed_at && (
													<div className="flex flex-col gap-4">
														<Tooltip>
															<TooltipTrigger asChild>
																<button
																	type="button"
																	onClick={() => clear(report.id)}
																>
																	<Check className="size-5 text-green-600" />
																</button>
															</TooltipTrigger>
															<TooltipContent>Clear single report</TooltipContent>
														</Tooltip>
														{session?.user.tags?.includes("admin")
															&& report.user_id && report.target_id && (
															<Tooltip>
																<TooltipTrigger asChild>
																	<button
																		type="button"
																		onClick={async () => {
																			await (talkjsAppId
																				? Conversation.observe({
																						userId: report.user_id!,
																						targetId: report.target_id!
																					})
																				: observeChat({
																						body: { user_id: report.user_id!, target_id: report.target_id! }
																					}));

																			const conversationId
																				= await newConversationId(
																					report.user_id!,
																					report.target_id!
																				);
																			setObservedConversation({ id: conversationId, userIds: [report.user_id!, report.target_id!] });
																		}}
																	>
																		<MessagesSquare className="size-5" />
																	</button>
																</TooltipTrigger>
																<TooltipContent>
																	Observe conversation
																</TooltipContent>
															</Tooltip>
														)}
													</div>
												)}
											</div>
											{report.message && (
												<p className="whitespace-pre-wrap select-text">{report.message}</p>
											)}
											{report.images && report.images.length > 0 && (
												<div className="flex flex-wrap gap-2">
													{report.images.map((image) => (
														<Link
															key={image}
															href={urls.media(image, "uploads")}
															target="_blank"
														>
															{!image.includes(".")
																|| /\.(?:jpg|jpeg|png|gif|webm)$/i.test(image)
																? (
																		<Image
																			alt="Report attachment"
																			className="rounded-md"
																			height={128}
																			src={urls.media(image, "uploads")}
																			width={128}
																		/>
																	)
																: (
																		image.split("-").pop()
																	)}
														</Link>
													))}
												</div>
											)}
										</div>
									))}
								</div>
							)}
				</div>
			</div>
		</>
	);
};

export const ReportsTab: FC<{ options: ListReportOptions; filtered: boolean }> = ({ options, filtered }) => {
	const reports = useReports(options);

	const grouped = useMemo(
		() => groupBy(reports, ({ target_id }) => target_id ?? ""),
		[reports]
	);

	return (
		<>
			<span>
				{reports.length}
				{" "}
				reports
			</span>
			<div className="flex flex-col gap-4">
				{entries(grouped).map(([targetId, reports]) => (
					<ProfileReportView
						key={targetId}
						filtered={filtered}
						order={options.order ?? "desc"}
						reports={reports}
						targetId={reports[0]?.target_id ?? undefined}
					/>
				))}
			</div>
		</>
	);
};
