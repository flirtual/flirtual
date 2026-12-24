import { useDialKit } from "dialkit";
import { useEffect } from "react";
import type { FC } from "react";

import { action, panel, select, unchanged } from "~/components/debug/controls";
import { holdData, holdQuery, replaceQuery } from "~/components/debug/hold-query";
import { holdPeople, person } from "~/fixtures/people";
import { conversationKey } from "~/hooks/use-conversations";
import { useDialog } from "~/hooks/use-dialog";
import { setLikeStreak } from "~/hooks/use-queue";
import { prospectKinds } from "~/matchmaking";
import type { ProspectKind, QueueResponse } from "~/matchmaking";
import { queueKey, relationshipKey } from "~/query";

import { prospects, queues } from "./fixtures";
import { ItsAMatch } from "./its-a-match";
import { OutOfLikesPasses } from "./out-of-likes-passes";

const { user: match } = person("nova");

const QueuePanel: FC = () => {
	const dialogs = useDialog();

	useEffect(() => {
		const releases = [
			holdPeople(),
			// There is no chat behind the match screen's button, so it opens as unavailable.
			holdData(conversationKey(match.id), null),
			...prospects.map((userId) => holdData(relationshipKey(userId), { blocked: false, matched: false, type: null }))
		];
		return () => releases.forEach((release) => release());
	}, []);

	const showMatch = (kind: ProspectKind) => {
		const dialog = (
			<ItsAMatch
				conversationId={match.id}
				kind={kind}
				userId={match.id}
				onClose={() => dialogs.remove(dialog)}
			/>
		);
		dialogs.add(dialog);
	};

	const showOutOfLikes = () => {
		const dialog = (
			<OutOfLikesPasses
				mode="love"
				reset={async () => dialogs.remove(dialog)}
				resetAt={new Date(Date.now() + 6 * 60 * 60 * 1000).toISOString()}
			/>
		);
		dialogs.add(dialog);
	};

	const { profiles, notice } = useDialKit("Queue", {
		profiles: select(...Object.keys(queues)),
		notice: select("Wider filters", "Liking streak"),
		dateMatch: action,
		homieMatch: action,
		outOfLikes: action
	}, {
		...panel("queue"),
		onAction: (path) => {
			if (path === "dateMatch") showMatch("love");
			if (path === "homieMatch") showMatch("friend");
			if (path === "outOfLikes") showOutOfLikes();
		}
	});

	useEffect(() => {
		if (profiles === unchanged && notice !== "Wider filters") return;
		const releases = prospectKinds.map((kind) => {
			const withNotice = (queue: QueueResponse): QueueResponse =>
				notice === "Wider filters" && !("error" in queue) ? { ...queue, notice: "fallback" } : queue;

			const queue = queues[profiles];
			return queue
				? replaceQuery(queueKey(kind), withNotice(queue))
				: holdQuery(queueKey(kind), withNotice);
		});
		return () => releases.forEach((release) => release());
	}, [profiles, notice]);

	useEffect(() => {
		if (notice !== "Liking streak") return;
		prospectKinds.forEach((kind) => setLikeStreak(kind, 8));
		return () => prospectKinds.forEach((kind) => setLikeStreak(kind, 0));
	}, [notice]);

	return null;
};

export default QueuePanel;
