import { Suspense } from "react";
import type { FC } from "react";

import { listReports, listUserModerationEvents } from "@flirtual/api-client";
import type { ListReportsData } from "@flirtual/api-client";
import type { User } from "~/api/user";
import { useQuery } from "~/query";

import { ModerationEntryRow, toModerationEntries } from "../moderation-entry";

const ModerationHistoryList: FC<{ userId: string; revision: string }> = ({ userId, revision }) => {
	const reportOptions: ListReportsData["query"] = { target_id: userId, reviewed: true, indef_shadowbanned: true };

	const events = useQuery({
		queryKey: ["moderation-events", userId, revision],
		queryFn: async () => (await listUserModerationEvents({ path: { user_id: userId } })).data,
		staleTime: 0
	});

	const reports = useQuery({
		queryKey: ["reports", reportOptions],
		queryFn: async () => (await listReports({ query: reportOptions })).data.results,
		staleTime: 0
	});

	const entries = toModerationEntries(events, reports);

	if (entries.length === 0) return <span className="text-sm">None</span>;

	return (
		<div className="flex flex-col gap-1">
			{entries.map((entry) => <ModerationEntryRow key={`${entry.kind}-${entry.id}`} entry={entry} />)}
		</div>
	);
};

export const ProfileModerationHistory: FC<{ user: User }> = ({ user }) => {
	// Moderation actions update these, so the list refetches after one.
	const revision = [
		user.bannedAt,
		user.autoShadowbannedAt,
		user.indefShadowbannedAt,
		user.warnShadowbannedAt,
		user.paymentsBannedAt,
		user.moderatorMessage
	].join();

	return (
		<div className="flex flex-col gap-1">
			<span className="font-bold">Moderation History:</span>
			<Suspense fallback={<span className="animate-pulse text-sm">Loading…</span>}>
				<ModerationHistoryList revision={revision} userId={user.id} />
			</Suspense>
		</div>
	);
};
