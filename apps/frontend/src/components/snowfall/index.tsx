/* eslint-disable react-refresh/only-export-components */
import { lazy } from "react";
import { withSuspense } from "with-suspense";

import { fun } from "~/features";
import { useHydrated } from "~/hooks/use-hydrated";
import { usePreferences } from "~/hooks/use-preferences";

export const snowfallOptions = ["always", "auto", "never"] as const;
export type SnowfallOption = typeof snowfallOptions[number];

// A week before Christmas to a week after New Year's. Months count from 0, as in Date.
export const snowfallSeason = {
	start: { month: 11, day: 18 },
	end: { month: 0, day: 8 }
} as const;

function isCheerful() {
	const { start, end } = snowfallSeason;
	const now = new Date();

	return (now.getMonth() === start.month && now.getDate() >= start.day)
		|| (now.getMonth() === end.month && now.getDate() <= end.day);
}

export function useSnowfall() {
	const [snowfall, setSnowfall] = usePreferences<SnowfallOption>("snowfall", "auto");

	const enabled = fun.includes("snowfall");
	const autoOn = enabled && isCheerful();
	const on = enabled && (snowfall === "always" || (snowfall === "auto" && autoOn));

	return {
		on,
		autoOn,
		snowfall,
		setSnowfall
	};
}

const SnowfallEffects = lazy(() => import("./effects"));

export const ConditionalSnowfall = withSuspense(() => {
	const { on } = useSnowfall();
	// A prerendered page knows neither the visitor's date nor their preference.
	const hydrated = useHydrated();
	if (!on || !hydrated) return null;

	return <SnowfallEffects />;
});
