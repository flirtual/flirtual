import { queryOptions, useSuspenseQueries, useSuspenseQuery } from "@tanstack/react-query";
import {
	Archive,
	ArrowRightLeft,
	AtSign,
	Baby,
	Bot,
	CalendarRange,
	Check,
	ChevronDown,
	ChevronLeft,
	ChevronRight,
	CreditCard,
	DoorOpen,
	ExternalLink,
	Eye,
	EyeOff,
	Files,
	FileText,
	Flag as FlagIcon,
	Gavel,
	Globe,
	Image as ImageIcon,
	ImageOff,
	Images,
	MailCheck,
	MailWarning,
	MailX,
	Megaphone,
	Plus,
	Scale,
	ShieldX,
	TextSearch,
	Trash2
} from "lucide-react";
import type { LucideIcon } from "lucide-react";
import { useState } from "react";
import type { FC, ReactNode } from "react";
import { useTranslation } from "react-i18next";
import { capitalize } from "remeda";
import { twMerge } from "tailwind-merge";
import { withSuspense } from "with-suspense";

import { createFlag } from "@flirtual/api-client";
import type { ModerationEvent, Report } from "@flirtual/api-client";
import type { ProfileImage } from "~/api/user/profile/images";
import { banReasonsOptions, byId, deleteReasonsOptions, gendersOptions, reportReasonsOptions, warnReasonsOptions } from "~/data";
import { useDialog } from "~/hooks/use-dialog";
import { useOptionalSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useUser } from "~/hooks/use-user";
import { useLocale } from "~/i18n";
import { invalidate } from "~/query";
import { urls } from "~/urls";
import { toCamelObject } from "~/utilities";

import { Button } from "./button";
import { CopyClick } from "./copy-click";
import { DateTimeRelative } from "./datetime-relative";
import { Dialog, DialogContent, DialogTitle } from "./dialog/dialog";
import { DiscordIcon } from "./icons";
import { Image } from "./image";
import { InlineLink } from "./inline-link";
import { WarnDialog } from "./profile/dropdown/submenus/moderate/actions/warn";
import { getCountryImage, getCountryName } from "./profile/pill/country";
import { ImageToolbar } from "./profile/profile-image-display";
import { TimeRelative } from "./time-relative";
import { Tooltip, TooltipContent, TooltipTrigger } from "./tooltip";
import { UserAvatar } from "./user-avatar";

type ModerationEventType = ModerationEvent["type"];

// Moderation.Event's reviewable types: flags, and acknowledgements of a warning.
const reviewableModerationEventTypes: ReadonlyArray<ModerationEventType> = [
	"flagged_keyword",
	"flagged_bio",
	"flagged_domain",
	"flagged_duplicate",
	"flagged_image",
	"flagged_duplicate_image",
	"subscription_transferred",
	"flagged_registered_underage",
	"flagged_honeypot",
	"flagged_age_range",
	"flagged_country",
	"warn_acknowledged"
];

interface EntryColor { border: string; icon: string }

const gray: EntryColor = { border: "border-l-black-20", icon: "text-black-20" };
const red: EntryColor = { border: "border-l-red-500", icon: "text-red-500" };
const yellow: EntryColor = { border: "border-l-yellow-500", icon: "text-yellow-500" };
const green: EntryColor = { border: "border-l-green-500", icon: "text-green-500" };

const entryTypes: Record<"report" | ModerationEventType, { title: string; Icon: LucideIcon; color: EntryColor }> = {
	report: { title: "New report", Icon: FlagIcon, color: gray },
	banned: { title: "User banned", Icon: Gavel, color: red },
	unbanned: { title: "User unbanned", Icon: Scale, color: green },
	indef_shadowbanned: { title: "User indefinitely shadowbanned", Icon: EyeOff, color: red },
	unindef_shadowbanned: { title: "User unshadowbanned", Icon: Eye, color: green },
	warned: { title: "User warned", Icon: MailWarning, color: yellow },
	warn_revoked: { title: "Warning revoked", Icon: MailX, color: green },
	warn_acknowledged: { title: "Warning acknowledged", Icon: MailCheck, color: green },
	payments_banned: { title: "Payments banned", Icon: CreditCard, color: red },
	payments_unbanned: { title: "Payments unbanned", Icon: CreditCard, color: green },
	image_removed: { title: "Image removed", Icon: ImageOff, color: red },
	image_quarantined: { title: "Illegal image removed", Icon: ShieldX, color: red },
	flagged_keyword: { title: "Keyword flagged", Icon: TextSearch, color: yellow },
	flagged_bio: { title: "Bio flagged", Icon: FileText, color: yellow },
	flagged_domain: { title: "New email domain", Icon: AtSign, color: gray },
	flagged_duplicate: { title: "Potential duplicate", Icon: Files, color: gray },
	flagged_image: { title: "Image auto-flagged", Icon: ImageIcon, color: gray },
	flagged_duplicate_image: { title: "Potential duplicate image", Icon: Images, color: yellow },
	subscription_transferred: { title: "Subscription transferred", Icon: ArrowRightLeft, color: red },
	flagged_registered_underage: { title: "Date of birth flagged (previously underage)", Icon: Baby, color: yellow },
	flagged_honeypot: { title: "Registration honeypot tripped", Icon: Bot, color: gray },
	flagged_age_range: { title: "Age range flagged", Icon: CalendarRange, color: yellow },
	flagged_country: { title: "Country flagged", Icon: Globe, color: yellow },
	appealed: { title: "Ban appealed", Icon: Megaphone, color: gray },
	deleted: { title: "Admin deleted user", Icon: Trash2, color: red },
	exit_survey: { title: "New exit survey", Icon: DoorOpen, color: gray },
	account_retained: { title: "Account retained", Icon: Archive, color: yellow }
};

const dataLabels: Record<string, string> = {
	gender_ids: "Genders",
	looking_for_ids: "Looking for"
};

// Mirrors Discord.deliver_webhook(:flagged_duplicate): identifiers that can't be
// shared by chance are red, IP addresses yellow.
const certainDuplicateTypes = new Set(["email", "APNS token", "FCM token", "Discord ID", "device ID", "connection"]);

// Details shown some other way, or of no use to a moderator.
const hiddenDetails = new Set([
	"discord_channel",
	"discord_message_id",
	"discord_message_ids",
	"image_id",
	"image_key",
	"image_url",
	"hash",
	"match_event_id",
	"match_image_ids",
	"username",
	"moderator_username",
	"context",
	"classifications",
	"classification",
	"categories",
	"duplicate_ban_urls",
	"duplicate_user_ids",
	"shadowbanned",
	"disabled",
	"ban_id",
	"reason_text",
	"key",
	"flags",
	"flags_text",
	"reason",
	"domain",
	"provider",
	"type",
	"text",
	"distance",
	"previous_born_at",
	"born_at",
	"from_revenuecat_id",
	"to_revenuecat_id",
	"unknown_ban_count"
]);

export type ModerationEntry = { id: string; createdAt: string } & (
	| { kind: "event"; event: ModerationEvent }
	| { kind: "report"; report: Report }
);

// Each list is in API order; the stable sort only breaks ties by kind, matching
// ModerationCursor, since ShortUUIDs don't sort like the database's UUIDs.
// eslint-disable-next-line react-refresh/only-export-components
export function toModerationEntries(
	events: Array<ModerationEvent>,
	reports: Array<Report>,
	order: "asc" | "desc" = "desc"
): Array<ModerationEntry> {
	const direction = order === "asc" ? 1 : -1;

	return [
		...events.map((event) => ({ kind: "event" as const, id: event.id, createdAt: event.created_at, event })),
		...reports.map((report) => ({ kind: "report" as const, id: report.id, createdAt: report.created_at, report }))
	].sort((a, b) => direction * (a.createdAt.localeCompare(b.createdAt) || a.kind.localeCompare(b.kind)));
}

function text(value: unknown): string | undefined {
	if (Array.isArray(value)) return value.length > 0 ? value.join(", ") : undefined;
	if (typeof value === "string" || typeof value === "number") return String(value);
}

function isUrl(value: unknown): value is string {
	return typeof value === "string" && /^https?:\/\//.test(value);
}

function humanize(key: string): string {
	return capitalize(key.replaceAll("_", " ").toLowerCase())
		.replaceAll(/\b(id|url)(s?)\b/gi, (_, word: string, plural: string) => word.toUpperCase() + plural);
}

const UserName: FC<{ userId: string; fallback?: string; className?: string; markBanned?: boolean }> = withSuspense(({ userId, fallback, className, markBanned }) => {
	const user = useUser(userId);
	const name = user ? user.profile.display_name || user.profile.slug : fallback ?? "Deleted user";

	return (
		<span className={className}>
			{markBanned && user?.banned_at && <Gavel className="mr-1 inline size-4 shrink-0 align-[-0.125em]" />}
			{user
				? (
						<InlineLink
							className="underline"
							highlight={false}
							href={urls.profile(userId)}
						>
							{name}
						</InlineLink>
					)
				: <span className="italic">{name}</span>}
			{" "}
			<CopyClick value={userId}>
				<span className="hover:underline">{`(${userId})`}</span>
			</CopyClick>
		</span>
	);
}, {
	fallback: ({ userId, className }) => <span className={twMerge("animate-pulse", className)}>{userId}</span>
});

const SubjectAvatar: FC<{ userId: string }> = withSuspense(({ userId }) => {
	const user = useUser(userId);

	return (
		<UserAvatar
			className="size-7 shrink-0 rounded-full object-cover"
			height={28}
			user={user}
			variant="icon"
			width={28}
		/>
	);
}, {
	fallback: () => <span className="size-7 shrink-0 animate-pulse rounded-full bg-black-50/20" />
});

const Subject: FC<{ userId?: string; fallback?: string }> = ({ userId, fallback }) => (
	<div className="flex items-center gap-2">
		{userId
			? (
					<>
						<SubjectAvatar userId={userId} />
						<UserName markBanned className="text-lg" fallback={fallback} userId={userId} />
					</>
				)
			: <span className="text-lg italic">{fallback ?? "Deleted user"}</span>}
	</div>
);

const UserDisplayName: FC<{ userId: string; fallback?: string }> = withSuspense(({ userId, fallback }) => {
	const user = useUser(userId);

	return (
		<span className={twMerge("max-w-40 shrink-0 truncate font-semibold", !user && "italic")}>
			{user ? user.profile.display_name || user.profile.slug : fallback ?? "Deleted user"}
		</span>
	);
}, {
	fallback: () => <span className="w-20 shrink-0 animate-pulse rounded-sm bg-black-50/20" />
});

// The Discord-style **bold** that flag context highlights keywords with.
const InlineMarkdown: FC<{ children: string }> = ({ children }) => (
	<>
		{children.split(/(\*\*[^*]+\*\*)/).map((part, index) => {
			const bold = /^\*\*([^*]+)\*\*$/.exec(part);

			// eslint-disable-next-line react/no-array-index-key
			return bold ? <strong key={index}>{bold[1]}</strong> : part;
		})}
	</>
);

const enumDetails = new Set(["source", "declaration", "method", "platform", "store"]);

const enumLabels: Record<string, string> = {
	self_declared: "Self-declared",
	guardian_declared: "Guardian-declared"
};

function enumLabel(value: string): string {
	const key = value.toLowerCase();
	return enumLabels[key] ?? capitalize(key.replaceAll("_", " "));
}

function DetailValue({ name, value }: { name: string; value: unknown }): ReactNode {
	if (Array.isArray(value)) return value.length === 0 ? "None" : value.map((item) => text(item) ?? JSON.stringify(item)).join(", ");
	if (typeof value === "string" && enumDetails.has(name) && /^\w+$/.test(value)) return enumLabel(value);
	if (isUrl(value)) {
		return (
			<InlineLink className="underline" highlight={false} href={value}>
				{value}
			</InlineLink>
		);
	}

	if (value === null || value === undefined) return "None";
	if (typeof value === "boolean") return value ? "Yes" : "No";
	if (typeof value === "object") {
		return Object.entries(value).map(([key, item], index) => (
			<span key={key}>
				{index > 0 && ", "}
				{`${humanize(key)}: `}
				<DetailValue name={key} value={item} />
			</span>
		));
	}

	return <InlineMarkdown>{String(value)}</InlineMarkdown>;
}

const Field: FC<{ label: string; children: ReactNode }> = ({ label, children }) => (
	<span className="wrap-break-word whitespace-pre-wrap">
		<span className="font-bold">
			{label}
			:
		</span>
		{" "}
		{children}
	</span>
);

const BanSummary: FC<{ ban?: ModerationEvent | null; url?: string }> = ({ ban, url }) => {
	const [locale] = useLocale();
	const { data: banReasons } = useSuspenseQuery({ ...banReasonsOptions({ locale }), select: byId });
	const username = text(ban?.details.username);
	const reason = ban && ((ban.reason_id && banReasons[ban.reason_id]?.name) || text(ban.details.reason_text));

	return (
		<span className="flex flex-wrap items-center gap-x-1">
			{ban
				? (
						<>
							{ban.user_id
								? <UserName fallback={username} userId={ban.user_id} />
								: <span className="italic">{username ?? "Deleted user"}</span>}
							{reason && <span>-</span>}
							<InlineLink
								className="flex flex-wrap gap-x-1 hover:underline"
								highlight={false}
								href={urls.moderation.queue({ tab: "logs", eventId: ban.id })}
							>
								{reason && <span>{reason}</span>}
								<span className="text-black-50 dark:text-white-50">
									(
									<DateTimeRelative options={{ dateStyle: "medium", timeStyle: undefined }} value={ban.created_at} />
									)
								</span>
							</InlineLink>
						</>
					)
				: <span className="italic">Banned user (not found)</span>}
			{url && (
				<InlineLink highlight={false} href={url}>
					<DiscordIcon className="size-4" />
				</InlineLink>
			)}
		</span>
	);
};

const DateOfBirthSource: FC<{ userId?: string }> = withSuspense(({ userId }) => {
	const user = useUser(userId);
	return user?.born_at ? `Date of birth (${user.born_at})` : "Date of birth";
}, {
	fallback: () => <span className="animate-pulse">Date of birth</span>
});

// A { tag: score } map, or the Discord embed's text for backfilled events.
function classificationsText(value: unknown): string | undefined {
	if (typeof value === "string") return value.replaceAll("`", "");
	if (!value || typeof value !== "object") return;

	return Object.entries(value as Record<string, number>)
		.sort(([, a], [, b]) => b - a)
		.map(([tag, score]) => `${tag} ${Number(score).toFixed(2)}`)
		.join(", ") || undefined;
}

// Events backfilled from Discord carry their text in different keys.
function eventSummary(event: ModerationEvent): string | undefined {
	const { details } = event;

	switch (event.type) {
		case "flagged_keyword":
			return details.context ? undefined : text(details.flags) ?? text(details.flags_text);
		case "flagged_bio":
			return text(details.reason) ?? text(details.flags_text);
		case "flagged_domain":
			return text(details.domain);
		case "flagged_duplicate": {
			const type = text(details.provider ?? details.type);
			return [type && capitalize(type), text(details.text)].filter(Boolean).join(": ") || undefined;
		}
		case "flagged_image":
			return text(details.classification) ?? text(details.categories);
		case "flagged_duplicate_image":
			return details.distance === undefined ? undefined : `Distance: ${details.distance}`;
		case "flagged_registered_underage":
			return `${text(details.previous_born_at) ?? "?"} → ${text(details.born_at) ?? "?"}`;
		case "flagged_age_range":
			return `${details.agemin ?? "?"}–${details.agemax ?? "?"}`;
		case "flagged_country": {
			const country = text(details.country);
			return country && `${details.source === "ip" ? "IP address" : "Profile"}: ${country.toUpperCase()}`;
		}
		default:
			return undefined;
	}
}

function entryStatus(entry: ModerationEntry): string | undefined {
	if (entry.kind === "report") return entry.report.reviewed_at ? "cleared" : undefined;
	if (entry.event.reviewed_at) return "reviewed";
	if (entry.event.revoked_at) return "revoked";
}

function useEntry(entry: ModerationEntry) {
	const [locale] = useLocale();
	const [
		{ data: banReasons },
		{ data: warnReasons },
		{ data: reportReasons },
		{ data: deleteReasons }
	] = useSuspenseQueries({
		queries: [
			queryOptions({ ...banReasonsOptions({ locale }), select: byId }),
			queryOptions({ ...warnReasonsOptions({ locale }), select: byId }),
			queryOptions({ ...reportReasonsOptions({ locale }), select: byId }),
			queryOptions({ ...deleteReasonsOptions({ locale }), select: byId })
		]
	});

	const type = entry.kind === "event" ? entry.event.type : "report";
	// A reason's id is unique only within its own file, the one this kind of entry takes them from.
	const reasons: Partial<Record<string, { name: string }>> = type === "banned"
		? banReasons
		: type === "warned"
			? warnReasons
			: type === "report"
				? reportReasons
				: type === "exit_survey"
					? deleteReasons
					: {};
	const details = entry.kind === "event" ? entry.event.details : {};
	const reasonId = entry.kind === "event" ? entry.event.reason_id : entry.report.reason_id;
	const status = entryStatus(entry);
	const { title, Icon, color } = entryTypes[type];

	return {
		Icon,
		title: type === "warned"
			? [title, details.shadowbanned && "shadowbanned", details.disabled && "disabled"].filter(Boolean).join(" + ")
			: title,
		color: type === "flagged_duplicate"
			? (details.type === "IP address"
					? yellow
					: certainDuplicateTypes.has(String(details.type)) || String(details.type).endsWith("(connection updated)")
						? red
						: gray)
			: type === "flagged_duplicate_image"
				? (details.distance === 0 ? red : yellow)
				: type === "warned" && entry.kind === "event" && entry.event.acknowledged_at
					? gray
					: color,
		reasonName: (reasonId && (reasons[reasonId]?.name ?? reasonId)) || text(details.reason_text),
		summary: entry.kind === "event" ? eventSummary(entry.event) : undefined,
		subjectId: (entry.kind === "event" ? entry.event.user_id : entry.report.target_id) ?? undefined,
		actorId: (entry.kind === "event" ? entry.event.moderator_id : entry.report.user_id) ?? undefined,
		username: text(details.username),
		anonymous: entry.kind === "event" && entry.event.type === "exit_survey",
		message: (entry.kind === "event" ? entry.event.message : entry.report.message) ?? undefined,
		status,
		reviewable: !status
			&& (entry.kind === "report" || reviewableModerationEventTypes.includes(entry.event.type))
	};
}

type ReviewHandler = (entry: ModerationEntry) => Promise<unknown>;

const ReviewButton: FC<{ entry: ModerationEntry; onReview: ReviewHandler; className?: string }> = ({ entry, onReview, className }) => {
	const [reviewing, setReviewing] = useState(false);

	return (
		<Tooltip>
			<TooltipTrigger asChild>
				<button
					className="h-fit disabled:opacity-50"
					disabled={reviewing}
					type="button"
					onClick={() => {
						setReviewing(true);
						void onReview(entry).finally(() => setReviewing(false));
					}}
				>
					<Check className={twMerge("size-4 text-green-600", className)} />
				</button>
			</TooltipTrigger>
			<TooltipContent>{entry.kind === "report" ? "Clear report" : "Mark reviewed"}</TooltipContent>
		</Tooltip>
	);
};

const ResendWarningButton: FC<{ entry: ModerationEntry; onReview: ReviewHandler }> = ({ entry, onReview }) => {
	const dialogs = useDialog();
	const event = entry.kind === "event" && entry.event.type === "warn_acknowledged" ? entry.event : undefined;
	const user = useUser(event?.user_id);

	const { reason_id: reasonId, message, details } = event?.warn ?? {};
	if (!user || !reasonId || !message) return null;

	return (
		<Tooltip>
			<TooltipTrigger asChild>
				<button
					className="h-fit"
					type="button"
					onClick={() => {
						const dialog = (
							<WarnDialog
								initial={{ reasonId, message, shadowban: !!details?.shadowbanned }}
								user={user}
								onClose={() => dialogs.remove(dialog)}
								onWarn={() => onReview(entry)}
							/>
						);
						dialogs.add(dialog);
					}}
				>
					<MailWarning className="size-5 text-yellow-500" />
				</button>
			</TooltipTrigger>
			<TooltipContent>Re-send warning</TooltipContent>
		</Tooltip>
	);
};

interface EntryImage {
	key: string;
	src: string;
	full: string;
	image?: ProfileImage;
	userId?: string;
}

function isImageKey(key: string): boolean {
	return !key.includes(".") || /\.(?:jpg|jpeg|png|gif|webm)$/i.test(key);
}

function entryImages(entry: ModerationEntry): Array<EntryImage> {
	if (entry.kind === "report") {
		return (entry.report.images ?? []).filter(isImageKey).map((key) => {
			const source = urls.media(key, "uploads");
			return { key, src: source, full: source };
		});
	}

	const { details } = entry.event;
	const imageId = text(details.image_id);
	const ids = [imageId, ...[details.match_image_ids].flat().map(text)].filter(Boolean) as Array<string>;

	const images = ids.flatMap((id): Array<EntryImage> => {
		const found = entry.event.images?.find(({ image }) => image.id === id);
		const image = found && toCamelObject<ProfileImage>(found.image);
		const source = image && urls.image(image, "profile");
		const full = image && urls.image(image, "full");
		if (found && source && full) {
			return [{
				key: id,
				src: source,
				full,
				image,
				userId: found.user_id
			}];
		}

		return id === imageId && isUrl(details.image_url)
			? [{ key: id, src: details.image_url, full: details.image_url }]
			: [];
	});

	return images.length === 0 && isUrl(details.image_url)
		? [{ key: details.image_url, src: details.image_url, full: details.image_url }]
		: images;
}

// Opens like a profile's images, with the toolbar for those still on a profile.
const EntryImages: FC<{ images: Array<EntryImage>; small?: boolean }> = ({ images, small = false }) => {
	const [index, setIndex] = useState<number | null>(null);
	const session = useOptionalSession();
	const { t } = useTranslation();

	const current = index === null ? undefined : images[index];
	const step = (delta: number) =>
		setIndex((index) => index === null ? index : (index + delta + images.length) % images.length);

	return (
		<>
			<div className="flex flex-wrap gap-2">
				{images.map((image, imageIndex) => (
					<button key={image.key} className="w-fit" type="button" onClick={() => setIndex(imageIndex)}>
						<Image
							alt=""
							className={twMerge("w-auto rounded-md", small ? "max-h-32" : "max-h-64")}
							height={small ? 128 : 256}
							src={image.src}
							width={small ? 128 : 256}
						/>
					</button>
				))}
			</div>
			<Dialog open={!!current} onOpenChange={(open) => !open && setIndex(null)}>
				<DialogContent
					border={false}
					className="max-w-full overflow-hidden rounded-none outline-hidden desktop:max-w-[95svw] desktop:rounded-xl"
					onKeyDown={(event) => {
						if (event.key === "ArrowLeft") step(-1);
						if (event.key === "ArrowRight") step(1);
					}}
					onOpenAutoFocus={(event) => {
						event.preventDefault();
						(event.currentTarget as HTMLElement | null)?.focus();
					}}
				>
					<DialogTitle className="sr-only">{t("view_image")}</DialogTitle>
					{current && (
						<>
							<div className="relative max-h-[80vh] w-full bg-black-90">
								{images.length > 1 && (
									<div className="absolute z-10 flex size-full">
										<button
											className="group flex h-full w-1/4 items-center justify-start px-8 pl-[calc(2rem+var(--safe-area-inset-left,0rem))] opacity-70 outline-hidden transition-opacity hover:opacity-100 desktop:px-8"
											type="button"
											onClick={() => step(-1)}
										>
											<ChevronLeft className="size-10 rounded-md text-white-10 drop-shadow-sm group-focus-visible:ring-2 group-focus-visible:ring-white-10" />
										</button>
										<button
											className="group ml-auto flex h-full w-1/4 items-center justify-end px-8 pr-[calc(2rem+var(--safe-area-inset-right,0rem))] opacity-70 outline-hidden transition-opacity hover:opacity-100 desktop:px-8"
											type="button"
											onClick={() => step(1)}
										>
											<ChevronRight className="size-10 rounded-md text-white-10 drop-shadow-sm group-focus-visible:ring-2 group-focus-visible:ring-white-10" />
										</button>
									</div>
								)}
								<Image
									alt=""
									className="relative mx-auto max-h-[80vh] w-auto object-contain touch-callout-default"
									src={current.full}
								/>
							</div>
							{session?.user?.tags?.includes("moderator") && (current.image
								? (
										<ImageToolbar
											image={current.image}
											userId={current.userId}
											onDeleted={() => invalidate({ queryKey: ["mod-queue"] })}
										/>
									)
								: <ImageToolbar url={current.full} />)}
						</>
					)}
				</DialogContent>
			</Dialog>
		</>
	);
};

const DomainActions: FC<{ domain: string }> = ({ domain }) => {
	const toasts = useToast();
	const [adding, setAdding] = useState(false);

	return (
		<div className="flex flex-wrap gap-2">
			<InlineLink
				className="flex h-8 items-center gap-2 rounded-xl bg-white-50 px-3 font-montserrat text-xs font-semibold text-black-80 shadow-brand-1"
				highlight={false}
				href={urls.moderation.checkDomain(domain)}
				rel="noreferrer"
				target="_blank"
			>
				Check domain
				<ExternalLink className="size-3.5" />
			</InlineLink>
			<Button
				Icon={Plus}
				kind="secondary"
				pending={adding}
				size="xs"
				onClick={async () => {
					setAdding(true);
					await createFlag({ body: { type: "email", flag: domain } })
						.then(() => toasts.add("Blocked domain"))
						.catch(toasts.addError)
						.finally(() => setAdding(false));
				}}
			>
				Block domain
			</Button>
		</div>
	);
};

const FlaggedCountry: FC<{ country: string; source: unknown }> = ({ country, source }) => {
	const [locale] = useLocale();

	return (
		<div className="flex flex-col gap-1">
			<span className="flex items-center gap-2 font-semibold">
				<img className="aspect-4/3 h-5 shrink-0 rounded-sm" src={getCountryImage(country)} />
				{getCountryName(locale, country) ?? country.toUpperCase()}
			</span>
			<span className="text-sm">
				<Field label="Source">{source === "ip" ? "IP address" : "Profile"}</Field>
			</span>
		</div>
	);
};

function useEntryBody(entry: ModerationEntry, compact: boolean): { content: Array<ReactNode>; fields: Array<ReactNode> } {
	const { reasonName, summary, actorId, message } = useEntry(entry);
	const [locale] = useLocale();
	const { data: genders } = useSuspenseQuery({ ...gendersOptions({ locale }), select: byId });
	const images = entryImages(entry);
	const content: Array<ReactNode> = [];
	const fields: Array<ReactNode> = [];

	const exitSurvey = entry.kind === "event" && entry.event.type === "exit_survey";
	const country = entry.kind === "event" && entry.event.type === "flagged_country"
		? text(entry.event.details.country)
		: undefined;

	if (country && entry.kind === "event") content.push(<FlaggedCountry key="country" country={country} source={entry.event.details.source} />);
	else if (summary) content.push(<span key="summary" className="font-semibold wrap-break-word"><InlineMarkdown>{summary}</InlineMarkdown></span>);
	if (message && !exitSurvey) content.push(<p key="message" className="wrap-break-word whitespace-pre-wrap select-text">{message}</p>);

	if (entry.kind === "report") {
		if (images.length > 0) content.push(<EntryImages key="images" images={images} small={compact} />);
		if (reasonName) fields.push(<Field key="reason" label="Reason">{reasonName}</Field>);
		if (entry.report.reviewed_at) {
			fields.push(
				<Field key="cleared" label="Cleared">
					<DateTimeRelative value={entry.report.reviewed_at} />
				</Field>
			);
		}
		fields.push(
			<InlineLink
				key="reports"
				className="underline"
				highlight={false}
				href={urls.moderation.queue({ tab: "reports", targetId: entry.report.target_id ?? undefined })}
			>
				View reports
			</InlineLink>
		);

		return { content, fields };
	}

	const { event } = entry;
	const { details } = event;
	const context = [details.context].flat().map(text).filter(Boolean) as Array<string>;
	const classifications = classificationsText(details.classifications);
	const domain = text(details.domain);
	const duplicateUserIds = [details.duplicate_user_ids].flat().map(text).filter(Boolean) as Array<string>;
	const banUrls = [details.duplicate_ban_urls].flat().filter(isUrl);
	const unknownBanCount = typeof details.unknown_ban_count === "number" ? details.unknown_ban_count : 0;
	const moderatorUsername = text(details.moderator_username);

	for (const [index, line] of context.entries()) {
		content.push(
			<p key={`context-${index}`} className="wrap-break-word whitespace-pre-wrap select-text">
				<InlineMarkdown>{line}</InlineMarkdown>
			</p>
		);
	}

	if (classifications) {
		content.push(
			<span key="classifications" className="wrap-break-word">
				{classifications}
			</span>
		);
	}

	if (images.length > 0) content.push(<EntryImages key="images" images={images} small={compact} />);

	if (event.type === "image_quarantined" && details.key) {
		content.push(
			<Field key="quarantined" label="Quarantined">
				{event.quarantine_url
					? (
							<InlineLink className="underline" highlight={false} href={event.quarantine_url}>
								{String(details.key)}
							</InlineLink>
						)
					: String(details.key)}
			</Field>
		);
	}

	if (event.type === "flagged_domain" && domain) content.push(<DomainActions key="domain" domain={domain} />);

	if (reasonName) fields.push(<Field key="reason" label="Reason">{reasonName}</Field>);
	if (exitSurvey) fields.push(<Field key="comment" label="Comment">{message ?? "None"}</Field>);

	if (actorId) {
		fields.push(<Field key="moderator" label="Moderator"><UserName fallback={moderatorUsername} userId={actorId} /></Field>);
	}
	else if (moderatorUsername) {
		fields.push(<Field key="moderator" label="Moderator">{moderatorUsername}</Field>);
	}
	else if (event.automatic) {
		fields.push(<Field key="moderator" label="Moderator">Automatic</Field>);
	}

	if (duplicateUserIds.length > 0 || banUrls.length > 0 || unknownBanCount > 0) {
		fields.push(
			<Field
				key="duplicates"
				label={event.type === "flagged_duplicate_image"
					? "Matching profiles"
					: event.type === "subscription_transferred" ? "Transferred from" : "Duplicates"}
			>
				{duplicateUserIds.length > 0 && (
					<button
						className="inline-flex items-center gap-1 underline"
						type="button"
						onClick={() => {
							for (const userId of new Set([event.user_id, ...duplicateUserIds])) {
								if (userId) window.open(urls.profile(userId), "_blank");
							}
						}}
					>
						Open all
						<ExternalLink className="size-3.5" />
					</button>
				)}
				<span className="flex flex-col">
					{duplicateUserIds.map((userId) => {
						const ban = event.duplicate_bans?.find((ban) => ban.user_id === userId);

						return ban
							? (
									<span key={userId} className="flex items-center gap-1">
										<Gavel className="size-3.5 shrink-0" />
										<BanSummary ban={ban} />
									</span>
								)
							: <UserName key={userId} userId={userId} />;
					})}
					{banUrls.map((url) => (
						<span key={url} className="flex items-center gap-1">
							<Gavel className="size-3.5 shrink-0" />
							<BanSummary url={url} />
						</span>
					))}
					{unknownBanCount > 0 && (
						<span className="flex items-center gap-1 italic">
							<Gavel className="size-3.5 shrink-0" />
							{unknownBanCount > 1 && `${unknownBanCount}x `}
							Banned user (not found)
						</span>
					)}
				</span>
			</Field>
		);
	}

	for (const [name, label] of [["from_revenuecat_id", "From RC customer"], ["to_revenuecat_id", "To RC customer"]] as const) {
		const revenuecatId = text(details[name]);
		if (!revenuecatId) continue;

		fields.push(
			<Field key={name} label={label}>
				<InlineLink className="underline" highlight={false} href={urls.moderation.revenuecatCustomer(revenuecatId)}>
					{revenuecatId}
				</InlineLink>
			</Field>
		);
	}

	if (event.type === "unbanned" || event.type === "appealed") {
		fields.push(<Field key="ban" label="Ban"><BanSummary ban={event.ban} /></Field>);
	}

	if (event.revoked_at) {
		fields.push(
			<Field key="revoked" label="Revoked">
				<DateTimeRelative value={event.revoked_at} />
				{event.revoked_by && (
					<>
						{" by "}
						<UserName userId={event.revoked_by} />
					</>
				)}
			</Field>
		);
	}

	if (event.acknowledged_at) {
		fields.push(
			<Field key="acknowledged" label="Acknowledged">
				<DateTimeRelative value={event.acknowledged_at} />
			</Field>
		);
	}

	if (event.reviewed_at) {
		fields.push(
			<Field key="reviewed" label="Reviewed">
				<DateTimeRelative value={event.reviewed_at} />
				{event.reviewed_by && (
					<>
						{" by "}
						<UserName userId={event.reviewed_by} />
					</>
				)}
			</Field>
		);
	}

	for (const [name, value] of Object.entries(details)) {
		if (hiddenDetails.has(name) || (country && (name === "country" || name === "source"))) continue;

		if (event.type === "banned" && name === "source" && (value === "date_of_birth" || value === "Date of birth")) {
			fields.push(<Field key={name} label="Source"><DateOfBirthSource userId={event.user_id ?? undefined} /></Field>);
			continue;
		}

		const dataLabel = dataLabels[name];
		if (dataLabel) {
			const names = [value].flat().map(text).filter(Boolean).map((id) => genders[id!]?.name ?? id);
			fields.push(<Field key={name} label={dataLabel}>{names.join(", ") || "None"}</Field>);
			continue;
		}

		fields.push(<Field key={name} label={humanize(name)}><DetailValue name={name} value={value} /></Field>);
	}

	return { content, fields };
}

export const ModerationEntryRow: FC<{
	entry: ModerationEntry;
	showUser?: boolean;
	onReview?: ReviewHandler;
}> = ({ entry, showUser = false, onReview }) => {
	const [expanded, setExpanded] = useState(false);
	const { title, Icon, color, summary, reasonName, message, subjectId, username, anonymous, status, reviewable } = useEntry(entry);

	const ExpandIcon = expanded ? ChevronDown : ChevronRight;
	const preview = summary ?? reasonName ?? message;
	const showSubject = showUser && !anonymous;

	return (
		<div className={twMerge("flex flex-col", status && "opacity-60")}>
			<div className="flex items-center gap-2">
				<button
					className="flex min-w-0 grow items-center gap-2 text-left text-sm hover:underline"
					type="button"
					onClick={() => setExpanded(!expanded)}
				>
					<ExpandIcon className="size-4 shrink-0" />
					<Icon className={twMerge("size-4 shrink-0", color.icon)} />
					<span className="shrink-0 font-bold">{title}</span>
					{showSubject && (subjectId
						? <UserDisplayName fallback={username} userId={subjectId} />
						: username && <span className="max-w-40 shrink-0 truncate font-semibold italic">{username}</span>)}
					{status && <span className="shrink-0">{`(${status})`}</span>}
					{preview && <span className="min-w-0 truncate">{preview}</span>}
					<TimeRelative elementProps={{ className: "ml-auto shrink-0 opacity-75" }} value={entry.createdAt} />
				</button>
				{onReview && (
					<span className="flex size-4 shrink-0">
						{reviewable && <ReviewButton entry={entry} onReview={onReview} />}
					</span>
				)}
			</div>
			{expanded && <ModerationEntryDetails entry={entry} showUser={showSubject} />}
		</div>
	);
};

const ModerationEntryDetails: FC<{ entry: ModerationEntry; showUser: boolean }> = ({ entry, showUser }) => {
	const { subjectId, actorId } = useEntry(entry);
	const { content, fields } = useEntryBody(entry, true);

	return (
		<div className="ml-1.75 flex flex-col gap-1 border-l-2 border-black-50/20 py-1 pl-4 text-sm dark:border-white-50/20">
			{showUser && (
				<Field label={entry.kind === "report" ? "Target" : "User"}>
					{subjectId ? <UserName userId={subjectId} /> : "None"}
				</Field>
			)}
			<Field label="Date">
				<CopyClick value={entry.createdAt}>
					<DateTimeRelative className="hover:underline" value={entry.createdAt} />
				</CopyClick>
			</Field>
			{entry.kind === "report" && (
				<Field label="Reporter">
					{actorId ? <UserName userId={actorId} /> : "Deleted user"}
				</Field>
			)}
			{content}
			{fields}
		</div>
	);
};

export const ModerationEntryCard: FC<{
	entry: ModerationEntry;
	onReview?: ReviewHandler;
}> = ({ entry, onReview }) => {
	const { title, Icon, color, subjectId, actorId, username, anonymous, status, reviewable } = useEntry(entry);
	const { content, fields } = useEntryBody(entry, false);

	return (
		<div
			className={twMerge(
				"flex flex-col gap-2 rounded-xl border-l-4 bg-white-30 p-4 dark:bg-black-80",
				color.border,
				status && "brightness-75"
			)}
		>
			<div className="flex justify-between gap-4">
				<div className="flex min-w-0 flex-col gap-1">
					<span
						suppressHydrationWarning
						className="text-xs text-black-50 first-letter:capitalize dark:text-white-50"
					>
						<TimeRelative value={entry.createdAt} />
						{" "}
						<DateTimeRelative value={entry.createdAt} />
					</span>
					<span className="flex items-center gap-2 text-lg font-semibold">
						<Icon className="size-5 shrink-0" />
						{title}
						{status && (
							<span className="text-sm font-normal text-black-50 dark:text-white-50">
								{`(${status})`}
							</span>
						)}
					</span>
					{!anonymous && <Subject fallback={username} userId={subjectId} />}
					{entry.kind === "report" && (
						<div className="flex items-baseline gap-1">
							Reporter:
							{actorId ? <UserName userId={actorId} /> : <span className="italic">Deleted user</span>}
						</div>
					)}
				</div>
				{onReview && reviewable && (
					<div className="flex h-fit gap-2">
						<ResendWarningButton entry={entry} onReview={onReview} />
						<ReviewButton className="size-5" entry={entry} onReview={onReview} />
					</div>
				)}
			</div>
			{content}
			{fields.length > 0 && <div className="flex flex-col text-sm">{fields}</div>}
		</div>
	);
};
