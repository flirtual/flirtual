import { useSuspenseQuery } from "@tanstack/react-query";

import type { Entitlement } from "~/generated/api";
import { listEntitlementsOptions, listEntitlementsQueryKey } from "~/generated/api/@tanstack/react-query.gen";

export const entitlementsKey = () => listEntitlementsQueryKey();

// The signed-in user's entitlements, newest first.
export function useEntitlements() {
	return useSuspenseQuery(listEntitlementsOptions()).data;
}

export function matchesPlatform(
	entitlement: Entitlement,
	platform: string,
	native: boolean
) {
	return (
		(entitlement.store === "chargebee" && (platform === "web" || !native))
		|| (entitlement.store === "app_store" && platform === "apple" && native)
		|| (entitlement.store === "play_store" && platform === "android" && native)
	);
}

export function managedElsewhere(
	entitlement: Entitlement,
	platform: string,
	native: boolean
) {
	return (
		native
		&& !!entitlement.active
		&& entitlement.kind === "subscription"
		&& entitlement.store !== "promotional"
		&& entitlement.store !== "stripe"
		&& !matchesPlatform(entitlement, platform, native)
	);
}
