import { useQuery as useTanstackQuery } from "@tanstack/react-query";

import { getUserOptions } from "@flirtual/api-client/react-query";
import type { User } from "~/api/user";
import type { Relationship } from "~/api/user/relationship";
import {
	relationshipFetcher,
	relationshipKey,
	useQuery,
	userFetcher,
	userKey,
} from "~/query";
import { isUid } from "~/utilities";

import { useSession } from "./use-session";

export function useUser(userId?: string | null): User | null {
	const { user: me } = useSession();

	const user = useQuery({
		queryKey: userKey(userId),
		// No one is null without waiting, which would show a loading state for them.
		initialData: userId ? undefined : null,
		queryFn: (context) => {
			if (userId && (isUid(userId) ? me.id === userId : me.profile.slug === userId))
				return me;

			return userFetcher(context);
		}
	});

	if (user?.id === me.id) return me;
	return user;
}

// Someone's active entitlements, which only they and moderators may read; undefined until loaded.
export function userEntitlementsOptions(userId: string) {
	return getUserOptions({ path: { user_id: userId }, query: { include: "entitlements" } });
}

export function useActiveEntitlements(userId: string) {
	return useTanstackQuery({
		...userEntitlementsOptions(userId),
		select: ({ entitlements }) => (entitlements ?? []).filter((entitlement) => entitlement.active)
	}).data;
}

export function useRelationship(userId: string): Relationship | null {
	return useQuery({
		queryKey: relationshipKey(userId),
		queryFn: relationshipFetcher,
	});
}

// eslint-disable-next-line react-hooks-extra/no-unnecessary-use-prefix
export function useUserCount() {
	return 100_000;
}
