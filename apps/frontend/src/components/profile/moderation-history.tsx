import { Suspense } from "react";
import type { FC } from "react";

import { listReportsOptions, listUserModerationEventsOptions } from "@flirtual/api-client/react-query";
import type { User } from "~/api/user";
import { useQuery } from "~/query";

import { ModerationEntryRow, toModerationEntries } from "../moderation-entry";

// Moderation actions refetch both, through `standingChanged`.
const ModerationHistoryList: FC<{ userId: string }> = ({ userId }) => {
	const events = useQuery({
		...listUserModerationEventsOptions({ path: { user_id: userId } }),
		staleTime: 0
	});

	const reports = useQuery({
		...listReportsOptions({ query: { target_id: userId, reviewed: true, indef_shadowbanned: true } }),
		staleTime: 0
	}).results;

	const entries = toModerationEntries(events, reports);

	if (entries.length === 0) return <span className="text-sm">None</span>;

	return (
		<div className="flex flex-col gap-1">
			{entries.map((entry) => <ModerationEntryRow key={`${entry.kind}-${entry.id}`} entry={entry} />)}
		</div>
	);
};

export const ProfileModerationHistory: FC<{ user: User }> = ({ user }) => {
	return (
		<div className="flex flex-col gap-1">
			<span className="font-bold">Moderation History:</span>
			<Suspense fallback={<span className="animate-pulse text-sm">Loading…</span>}>
				<ModerationHistoryList userId={user.id} />
			</Suspense>
		</div>
	);
};
