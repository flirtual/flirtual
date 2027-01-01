import { keepPreviousData, useInfiniteQuery, useSuspenseQueries } from "@tanstack/react-query";
import { Search, X } from "lucide-react";
import type { FC } from "react";
import { Suspense, useDeferredValue, useLayoutEffect, useMemo, useState } from "react";
import { useInView } from "react-intersection-observer";
import { useSearchParams } from "react-router";
import { twMerge } from "tailwind-merge";

import type { ModerationEvent } from "@flirtual/api-client";
import { listModerationEvents, listReports, reviewModerationEvent, reviewReport } from "@flirtual/api-client";
import { InputCheckbox, InputLabel, InputSwitch, InputText } from "~/components/inputs";
import { ModelCard } from "~/components/model-card";
import { ModerationEntryCard, toModerationEntries } from "~/components/moderation-entry";
import type { ModerationEntry } from "~/components/moderation-entry";
import { Tabs } from "~/components/tabs";
import { banReasonsOptions, deleteReasonsOptions, reportReasonsOptions, warnReasonsOptions } from "~/data";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useLocale } from "~/i18n";
import { invalidate } from "~/query";
import type { ModerationQueueTab } from "~/urls";

import { ReportsTab, UserDisplayName } from "./reports";

type ModerationEventType = ModerationEvent["type"];

type Category = Exclude<ModerationQueueTab, "all" | "reports">;

const categories: Record<Category, {
	label: string;
	types: Array<ModerationEventType>;
	reviewable: boolean;
	adminOnly?: boolean;
}> = {
	dupes: {
		label: "Dupes",
		types: ["flagged_duplicate", "flagged_duplicate_image", "subscription_transferred"],
		reviewable: true
	},
	flags: {
		label: "Flags",
		types: ["flagged_keyword", "flagged_bio", "flagged_domain", "flagged_honeypot", "flagged_registered_underage", "flagged_age_range", "flagged_country"],
		reviewable: true
	},
	pics: {
		label: "Pics",
		types: ["flagged_image"],
		reviewable: true
	},
	acks: {
		label: "Acks",
		types: ["warn_acknowledged"],
		reviewable: true
	},
	logs: {
		label: "Logs",
		types: [
			"banned",
			"unbanned",
			"indef_shadowbanned",
			"unindef_shadowbanned",
			"warned",
			"warn_revoked",
			"image_removed",
			"image_quarantined"
		],
		reviewable: false
	},
	admin: {
		label: "Admin",
		types: ["deleted", "payments_banned", "payments_unbanned", "appealed", "exit_survey", "account_retained"],
		reviewable: false,
		adminOnly: true
	}
};

const tabs: Array<{ id: ModerationQueueTab; label: string; adminOnly?: boolean }> = [
	{ id: "all", label: "All" },
	{ id: "reports", label: "Reports" },
	...Object.entries(categories).map(([id, { label, adminOnly }]) => ({ id: id as Category, label, adminOnly }))
];

const typeLabels: Record<ModerationEventType, string> = {
	banned: "Banned",
	unbanned: "Unbanned",
	indef_shadowbanned: "Indef. Shadowbanned",
	unindef_shadowbanned: "Indef. Shadowban Removed",
	warned: "Warned",
	warn_revoked: "Warning Revoked",
	warn_acknowledged: "Acknowledged",
	payments_banned: "Payments Banned",
	payments_unbanned: "Payments Unbanned",
	image_removed: "Pic removed",
	image_quarantined: "Quarantined",
	flagged_keyword: "Keyword",
	flagged_bio: "Bio",
	flagged_domain: "Domain",
	flagged_duplicate: "Duplicate",
	flagged_image: "Flagged",
	flagged_duplicate_image: "Duplicate Image",
	subscription_transferred: "Sub. transferred",
	flagged_registered_underage: "Prev. Underage",
	flagged_honeypot: "Honeypot",
	flagged_age_range: "Age Range",
	flagged_country: "Country",
	appealed: "Appealed",
	deleted: "Deleted",
	exit_survey: "Exit Survey",
	account_retained: "Account Retained"
};

// Moderation.Event's @duplicate_types.
const duplicateKinds = [
	{ type: "display name", label: "Display Name" },
	{ type: "username", label: "Username" },
	{ type: "email", label: "Email" },
	{ type: "IP address", label: "IP Address" },
	{ type: "device ID", label: "Device ID" },
	{ type: "APNS token", label: "APNS Token" },
	{ type: "FCM token", label: "FCM Token" },
	{ type: "Discord", label: "Discord" },
	{ type: "VRChat", label: "VRChat" },
	{ type: "FaceTime", label: "FaceTime" },
	{ type: "connections", label: "Connections" }
];

const pageSize = 50;

const Toggle: FC<{ id: string; label: string; value: boolean; onChange: (value: boolean) => void }> = ({ id, label, value, onChange }) => (
	<div className="flex items-center gap-2">
		<InputCheckbox id={id} value={value} onChange={onChange} />
		<InputLabel inline htmlFor={id}>{label}</InputLabel>
	</div>
);

interface ReasonIds {
	events: Array<string>;
	reports: Array<string>;
}

// Events take reasons from three files whose ids can collide, and the API can't yet tell them apart.
function useReasonIds(search: string): ReasonIds {
	const [locale] = useLocale();
	const [
		{ data: banReasons },
		{ data: warnReasons },
		{ data: reportReasons },
		{ data: deleteReasons }
	] = useSuspenseQueries({
		queries: [
			banReasonsOptions({ locale }),
			warnReasonsOptions({ locale }),
			reportReasonsOptions({ locale }),
			deleteReasonsOptions({ locale })
		]
	});

	return useMemo(() => {
		if (!search) return { events: [], reports: [] };
		const lowerSearch = search.toLowerCase();
		const matching = (reasons: ReadonlyArray<{ id: string; name: string }>) => reasons
			.filter(({ name }) => name.toLowerCase().includes(lowerSearch))
			.map(({ id }) => id);

		return {
			events: [...new Set([...matching(banReasons), ...matching(warnReasons), ...matching(deleteReasons)])],
			reports: matching(reportReasons)
		};
	}, [search, banReasons, warnReasons, reportReasons, deleteReasons]);
}

interface QueueOptions {
	types: Array<ModerationEventType>;
	eventId?: string;
	includeReports: boolean;
	search: string;
	reasonIds: ReasonIds;
	excludedDuplicateTypes: Array<string>;
	order: "asc" | "desc";
	reviewed: boolean;
	indefShadowbanned: boolean;
}

// Pages through events and reports together: each source returns up to a page
// after the cursor, and the merged page ends where either might continue.
async function fetchQueuePage(
	{ types, eventId, includeReports, search, reasonIds, excludedDuplicateTypes, order, reviewed, indefShadowbanned }: QueueOptions,
	cursor?: string
) {
	const [events, reports] = await Promise.all([
		types.length > 0
			? listModerationEvents({
					query: {
						types,
						event_id: eventId,
						search,
						reason_ids: reasonIds.events,
						excluded_duplicate_types: excludedDuplicateTypes,
						reviewed,
						order,
						limit: pageSize,
						cursor
					}
				}).then(({ data }) => data.results)
			: [],
		includeReports
			? listReports({
					query: {
						search,
						reason_ids: reasonIds.reports,
						reviewed,
						indef_shadowbanned: indefShadowbanned,
						order,
						limit: pageSize,
						cursor
					}
				}).then(({ data }) => data.results)
			: []
	]);

	const merged = toModerationEntries(events, reports, order);
	const entries = merged.slice(0, pageSize);
	const last = entries.at(-1);
	const more = merged.length > pageSize || events.length === pageSize || reports.length === pageSize;

	return {
		entries,
		next: more && last ? `${last.createdAt},${last.kind},${last.id}` : undefined
	};
}

const QueueList: FC<{ options: QueueOptions }> = ({ options }) => {
	const toasts = useToast();

	const { data, fetchNextPage, hasNextPage, isFetchingNextPage, isPlaceholderData } = useInfiniteQuery({
		queryKey: ["mod-queue", options] as const,
		queryFn: ({ queryKey: [, options], pageParam }) => fetchQueuePage(options, pageParam),
		initialPageParam: undefined as string | undefined,
		getNextPageParam: ({ next }) => next,
		placeholderData: keepPreviousData,
		staleTime: 0
	});

	const entries = data?.pages.flatMap(({ entries }) => entries) ?? [];

	const [loadMoreReference, loadMoreInView] = useInView();

	useLayoutEffect(() => {
		if (!loadMoreInView || !hasNextPage || isFetchingNextPage) return;
		void fetchNextPage();
	}, [loadMoreInView, hasNextPage, isFetchingNextPage, fetchNextPage]);

	const review = async (entry: ModerationEntry) => {
		try {
			if (entry.kind === "event") await reviewModerationEvent({ path: { event_id: entry.id } });
			else await reviewReport({ path: { report_id: entry.id } });
		}
		catch (reason) {
			toasts.addError(reason);
		}

		await invalidate({ queryKey: ["mod-queue"] });
	};

	if (!data) return <span className="animate-pulse">Loading…</span>;

	return (
		<div className={twMerge("flex flex-col gap-4", isPlaceholderData && "animate-pulse")}>
			<div className="flex flex-col gap-2">
				{entries.map((entry) => (
					<ModerationEntryCard
						key={`${entry.kind}-${entry.id}`}
						entry={entry}
						onReview={review}
					/>
				))}
			</div>
			{hasNextPage && (
				<div className="h-4" ref={loadMoreReference}>
					{isFetchingNextPage && <span className="animate-pulse">Loading…</span>}
				</div>
			)}
		</div>
	);
};

export const ModerationQueue: FC = () => {
	const { user: me } = useSession();
	const admin = !!me.tags?.includes("admin");

	const visibleTabs = tabs.filter(({ adminOnly }) => admin || !adminOnly);
	const visibleCategories = Object.entries(categories).filter(([, { adminOnly }]) => admin || !adminOnly);

	const [searchParameters, setSearchParameters] = useSearchParams();
	const tabParameter = searchParameters.get("tab");
	const tab = visibleTabs.find(({ id }) => id === tabParameter)?.id ?? "all";
	const targetId = searchParameters.get("targetId") || undefined;
	const userId = searchParameters.get("userId") || undefined;
	const eventId = (tab !== "reports" && searchParameters.get("eventId")) || undefined;
	const filtered = (tab === "reports" && !!(targetId || userId)) || !!eventId;

	const [search, setSearch] = useState("");
	const deferredSearch = useDeferredValue(search.trim());
	const reasonIds = useReasonIds(deferredSearch);

	const [orderOverride, setOrder] = useState<"asc" | "desc">();
	const order = orderOverride ?? (["all", "logs", "reports"].includes(tab) ? "desc" : "asc");
	const [toggles, setToggles] = useState<{ reviewed?: boolean; indefShadowbanned?: boolean }>({});
	const reviewed = toggles.reviewed ?? filtered;
	const indefShadowbanned = toggles.indefShadowbanned ?? filtered;

	// Hidden categories (on All) and event types.
	const [hidden, setHidden] = useState<Array<string>>(["image_removed"]);
	const shown = (key: string) => !hidden.includes(key);
	const setShown = (key: string, value: boolean) =>
		setHidden((previous) => value ? previous.filter((item) => item !== key) : [...previous, key]);

	// On Dupes, flagged duplicates split by the kind of identifier they share.
	const splitDuplicates = tab === "dupes";

	const filters: Array<{ key: string; label: string }> = tab === "all"
		? visibleTabs.filter(({ id }) => id !== "all").map(({ id, label }) => ({ key: id, label }))
		: tab === "reports"
			? []
			: categories[tab].types.flatMap((type) =>
					type === "flagged_duplicate" && splitDuplicates
						? duplicateKinds.map(({ type, label }) => ({ key: `duplicate:${type}`, label }))
						: [{ key: type, label: typeLabels[type] }]
				);

	const excludedDuplicateTypes = splitDuplicates
		? duplicateKinds.filter(({ type }) => !shown(`duplicate:${type}`)).map(({ type }) => type)
		: [];

	const types = tab === "all"
		? visibleCategories
				.filter(([category]) => shown(category))
				.flatMap(([, { types }]) => types.filter(shown))
		: tab === "reports"
			? []
			: categories[tab].types.filter((type) =>
					type === "flagged_duplicate" && splitDuplicates
						? excludedDuplicateTypes.length < duplicateKinds.length
						: shown(type)
				);

	const reviewable = tab === "all" || tab === "reports" || categories[tab].reviewable;

	const setTab = (id: ModerationQueueTab) => {
		setSearchParameters((previous) => {
			previous.set("tab", id);
			previous.delete("eventId");
			previous.delete("targetId");
			previous.delete("userId");
			return previous;
		});
		setOrder(undefined);
		if (filtered) setToggles({});
	};

	const clearFilter = (key: "eventId" | "targetId" | "userId") => {
		setSearchParameters((previous) => {
			previous.delete(key);
			return previous;
		});
		setToggles({});
	};

	return (
		<ModelCard
			data-sensitive
			className="desktop:max-w-4xl"
			containerProps={{ className: "gap-6 min-h-screen" }}
			title="Mod Queue"
		>
			<Tabs tabs={visibleTabs} value={tab} onChange={setTab} />
			<div className="flex flex-col gap-4 wide:flex-row wide:items-center">
				<div className="flex grow flex-col">
					<InputText
						className="grow"
						Icon={Search}
						placeholder="Search queue"
						value={search}
						onChange={setSearch}
					/>
				</div>
				<InputSwitch
					no="Oldest"
					value={order === "desc"}
					yes="Newest"
					onChange={(value) => setOrder(value ? "desc" : "asc")}
				/>
			</div>
			{filtered && (
				<div className="flex flex-wrap gap-2">
					{([
						["eventId", "Event", eventId && <span className="font-mono">{eventId}</span>],
						["targetId", "Target", targetId && <UserDisplayName userId={targetId} />],
						["userId", "Reporter", userId && <UserDisplayName userId={userId} />]
					] as const).map(([key, label, value]) => value && (
						<span key={key} className="flex items-center gap-1 rounded-full bg-white-40 px-3 py-1 text-sm dark:bg-black-60">
							{label}
							:
							{" "}
							{value}
							<button type="button" onClick={() => clearFilter(key)}>
								<X className="size-4" />
							</button>
						</span>
					))}
				</div>
			)}
			{filters.length > 1 && (
				<div className="flex flex-wrap gap-x-6 gap-y-2">
					{filters.map(({ key, label }) => (
						<Toggle
							id={`show-${key}`}
							key={key}
							label={label}
							value={shown(key)}
							onChange={(value) => setShown(key, value)}
						/>
					))}
				</div>
			)}
			<div className="flex flex-wrap gap-x-6 gap-y-2">
				{reviewable && (
					<Toggle
						id="reviewed"
						label="Include reviewed"
						value={reviewed}
						onChange={(value) => setToggles((previous) => ({ ...previous, reviewed: value }))}
					/>
				)}
				{(tab === "all" || tab === "reports") && (
					<Toggle
						id="indefShadowbanned"
						label="Include indef. shadowbanned"
						value={indefShadowbanned}
						onChange={(value) => setToggles((previous) => ({ ...previous, indefShadowbanned: value }))}
					/>
				)}
			</div>
			<Suspense fallback={<span className="animate-pulse">Loading…</span>}>
				{tab === "reports"
					? (
							<ReportsTab
								options={{
									reviewed,
									indef_shadowbanned: indefShadowbanned,
									search: deferredSearch,
									reason_ids: reasonIds.reports,
									order,
									...(targetId && { target_id: targetId }),
									...(userId && { user_id: userId })
								}}
								filtered={filtered}
							/>
						)
					: (
							<QueueList
								options={{
									types,
									eventId,
									includeReports: tab === "all" && !eventId && shown("reports"),
									search: deferredSearch,
									reasonIds,
									excludedDuplicateTypes,
									order,
									reviewed,
									indefShadowbanned
								}}
							/>
						)}
			</Suspense>
		</ModelCard>
	);
};
