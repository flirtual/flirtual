import invariant from "tiny-invariant";

import { debugPanel } from "~/components/debug/debug-panel";
import { preloadProfileData } from "~/components/profile";
import { i18n } from "~/i18n";
import { isLocale } from "~/i18n/languages";
import { prospectKinds } from "~/matchmaking";
import { metaMerge, rootMeta } from "~/meta";
import { preload, queueFetcher, queueKey } from "~/query";

import { SplitLayout } from "../matches/split-layout";
import type { Route } from "./+types/page";
import { Queue } from "./queue";
import { useRatingPrompt } from "./rating-prompt";

const QueuePanel = debugPanel(() => import("./debug-panel"));

// eslint-disable-next-line unused-imports/no-unused-vars
const discoverGroups = ["dates", "homies"] as const;
export type DiscoverGroup = (typeof discoverGroups)[number];

export const meta: Route.MetaFunction = (options) => {
	const { params: { locale }, matches: [,,,,{ id }] } = options;
	invariant(isLocale(locale));

	// Widened: without Homie Mode, the generated types only know "dates".
	const group = id as DiscoverGroup;

	const t = i18n.getFixedT(locale);

	return metaMerge([
		...rootMeta(options),
		{
			title: t("page_title", {
				name: group === "homies"
					? t("homie_mode")
					: t("browse")
			})
		}
	]);
};

export const handle = {
	preload: () => Promise.all([
		preloadProfileData(),
		...prospectKinds.map((prospectKind) => preload({
			queryKey: queueKey(prospectKind),
			queryFn: queueFetcher
		}))
	])
};

export const clientLoader = handle.preload;

export default function DiscoverPage({ matches: [,,,,{ id: group }] }: Route.ComponentProps) {
	useRatingPrompt();

	return (
		<>
			<QueuePanel />
			<SplitLayout>
				<Queue
					kind={({
						dates: "love",
						homies: "friend"
					} as const)[group] ?? "love"}
				/>
			</SplitLayout>
		</>
	);
}
