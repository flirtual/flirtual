import { useMutation, useSuspenseQuery } from "@tanstack/react-query";
import type { UseMutationOptions } from "@tanstack/react-query";

import { getProfileOptions } from "~/generated/api/@tanstack/react-query.gen";
import type { Profile } from "~/generated/api/types.gen";
import { invalidate, sessionKey, userKey } from "~/query";

// The API types each data id as its file's enum, but the inputs take ids from `@flirtual/data`,
// typed as plain strings; the API checks every id it receives.
export type LooseIds<T> = T extends string
	? string
	: T extends Array<infer U>
		? Array<LooseIds<U>>
		: T extends object
			? { [K in keyof T]: LooseIds<T[K]> }
			: T;

// What a profile's own forms need besides the profile itself.
const include = "prompts,preferences,custom_weights,advanced_filters";

export function ownProfileOptions(userId: string) {
	return getProfileOptions({ path: { user_id: userId }, query: { include } });
}

// The profile as its owner edits it, from the generated client.
export function useOwnProfile(userId: string): LooseIds<Profile> {
	return useSuspenseQuery(ownProfileOptions(userId)).data;
}

// Refetches what a profile write changed: the profile, and the session and user, which still
// read it through `/v1` until accounts move.
export async function profileChanged(userId: string) {
	await Promise.all([
		invalidate({ queryKey: ownProfileOptions(userId).queryKey }),
		invalidate({ queryKey: sessionKey() }),
		invalidate({ queryKey: userKey(userId) })
	]);
}

// A generated profile mutation that refetches what it changed before it resolves.
export function useProfileMutation<TData, TError, TVariables>(
	userId: string,
	options: UseMutationOptions<TData, TError, TVariables>
) {
	return useMutation({
		...options,
		onSuccess: () => profileChanged(userId)
	} as UseMutationOptions<TData, TError, LooseIds<TVariables>>);
}
