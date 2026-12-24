/* eslint-disable react-refresh/only-export-components */
import type { QueryFunctionContext, QueryKey, QueryState, UseMutationOptions, UseQueryOptions } from "@tanstack/react-query";
import { useMutation as _useMutation, useQuery as _useQuery, hashKey, MutationCache, QueryCache, QueryClient, QueryClientProvider, queryOptions } from "@tanstack/react-query";
import ms from "ms" with { type: "macro" };
import type { Dispatch, PropsWithChildren } from "react";
import { useDebugValue, useSyncExternalStore } from "react";

import type { GetConfigResponse } from "@flirtual/api-client";
import { apiErrorCode, getConfig, getProfile, getQueue, getRelationship, getSession, getUser, listTimezones } from "@flirtual/api-client";
import { getConfigQueryKey, listTimezonesQueryKey } from "@flirtual/api-client/react-query";

import { getAgeRange } from "./age-range";
import { isWretchError } from "./api/common";
import { sessionInclude, userInclude } from "./api/user";
import type { Session, User } from "./api/user";
import { reportAppOutdated } from "./capacitor";
import { development, server } from "./const";
import { log as _log } from "./log";
import type { ProspectKind, QueueIssue, QueueResponse } from "./matchmaking";
import { getPreferences } from "./preferences";
import { isUid } from "./utilities";

// A new data version means every list of `packages/data` entries changed with it.
export function configOptions() {
	return queryOptions({
		queryKey: getConfigQueryKey(),
		queryFn: async ({ queryKey, signal }) => {
			const previous = queryClient.getQueryData<GetConfigResponse>(queryKey);
			const { data: config } = await getConfig({ signal });

			if (previous && previous.data_version !== config.data_version)
				void queryClient.invalidateQueries({ queryKey: ["data"] });

			return config;
		}
	});
}

export const sessionKey = () => ["session"] as const;

// Signed out is no session: the API answers 404.
export async function sessionFetcher({ signal }: QueryFunctionContext<ReturnType<typeof sessionKey>>) {
	const { data, error, response } = await getSession({ query: { include: sessionInclude }, signal, throwOnError: false });
	if (response?.status === 404) return null;
	if (!data) throw error;
	return data as Session;
}

export const ageRangeKey = () => ["age-range"] as const;
export const ageRangeFetcher = () => getAgeRange();

// Timezones change with tzdb releases, so a day is fresh enough.
export function timezonesOptions() {
	return queryOptions({
		queryKey: listTimezonesQueryKey(),
		queryFn: async ({ signal }) => (await listTimezones({ signal })).data,
		staleTime: ms("1d")
	});
}

export const userKey = (userId?: string | null) => ["user", userId || null] as const;

// The user a key names, by id or by their profile's slug. Someone nobody may see, or who
// doesn't exist, is null.
export async function userFetcher({ queryKey: [, userId], signal }: QueryFunctionContext<ReturnType<typeof userKey>>) {
	if (!userId) return null;

	const id = isUid(userId) ? userId : await profileUserId(userId, signal);
	if (!id) return null;

	const { data, error, response } = await getUser({ path: { user_id: id }, query: { include: userInclude }, signal, throwOnError: false });
	if (response?.status === 404 || response?.status === 400) return null;
	if (!data) throw error;
	return data as User;
}

async function profileUserId(slug: string, signal: AbortSignal) {
	const { data, error, response } = await getProfile({ path: { profile_id: slug }, signal, throwOnError: false });
	if (response?.status === 404 || response?.status === 400) return null;
	if (!data) throw error;
	return data.user_id;
}

export const relationshipKey = (userId: string) => ["relationship", userId] as const;
export async function relationshipFetcher({ queryKey: [, userId], signal }: QueryFunctionContext<ReturnType<typeof relationshipKey>>) {
	if (!isUid(userId)) return null;
	const { data } = await getRelationship({ path: { user_id: userId }, signal });
	return data;
}

export const queueKey = (kind: ProspectKind) => ["queue", kind] as const;
export function queueFetcher({ queryKey: [, kind], signal }: QueryFunctionContext<ReturnType<typeof queueKey>>) {
	return fetchQueue(kind, signal);
}

// A queue, or what someone in trial must do before they see one.
export function fetchQueue(kind: ProspectKind, signal?: AbortSignal): Promise<QueueResponse> {
	return getQueue({ path: { kind }, signal })
		.then(({ data }) => data)
		.catch((reason: unknown) => {
			const code = apiErrorCode(reason);
			if (code !== "confirm_email" && code !== "finish_profile") throw reason;
			return { error: code } satisfies QueueIssue;
		});
}

export const likesYouKey = (filters?: { kind?: string; gender?: string }) => ["likes-you", filters ?? {}] as const;

export const conversationsKey = (filters?: { started: boolean }) => filters ? ["conversations", filters] as const : ["conversations"] as const;

export const preferencesKey = (key: string) => ["preferences", key] as const;
export function preferencesFetcher<T>({ queryKey: [, key] }: QueryFunctionContext<ReturnType<typeof preferencesKey>>) {
	return getPreferences<T>(key);
}

export async function preloadAll() {
	log("preloadAll()");

	await Promise.all([
		// `staleTime: 0` to force a refetch on every hard-reload.
		preload({ ...configOptions(), staleTime: 0 }),
		preload({ queryKey: sessionKey(), queryFn: sessionFetcher, staleTime: 0 }),

		preload({ queryKey: ageRangeKey(), queryFn: ageRangeFetcher, staleTime: Number.POSITIVE_INFINITY })
	]).catch((reason) => {
		log("preloadAll() failed: %o", reason);
	});
}

const log = _log.extend("query");

export const queryClient = new QueryClient({
	queryCache: new QueryCache({ onError: reportAppOutdated }),
	mutationCache: new MutationCache({ onError: reportAppOutdated }),
	defaultOptions: {
		queries: {
			throwOnError: true,
			retry: development
				// Never retry failed queries in development.
				? false
				: (attempt, error) => {
						if (error.name === "TimeoutError") return true;
						if (isWretchError(error) && [400, 401, 403, 429].includes(error.status)) return false;
						// The generated client throws the API's error body, which carries no status.
						const code = apiErrorCode(error);
						if (code !== undefined && code !== "internal_error") return false;
						return true;
					},
			retryDelay: (attempt) => Math.min(100 * 2 ** attempt, 60000),
			staleTime: ms("5m"),
			gcTime: ms("1h"),
		},
	},
});

// @ts-expect-error: https://github.com/DeeCode-inc/tanstack-query-chrome-devtools
globalThis.__TANSTACK_QUERY_CLIENT__ = queryClient;

const queryCache = queryClient.getQueryCache();

interface Meta extends Record<string, unknown> {
	cacheTime?: number;
}

declare module "@tanstack/react-query" {
	interface Register {
		queryMeta: Meta;
		mutationMeta: Meta;
	}
}

export type MinimalQueryOptions<T> = Pick<UseQueryOptions<T, Error, T, QueryKey>, "placeholderData">;

export async function evictQueries() {
	log("evictQueries()");

	await queryClient.resetQueries();
}

// React Query rethrows cached errors on mount instead of refetching.
export async function evictErrors() {
	log("evictErrors()");

	await queryClient.resetQueries({ predicate: ({ state }) => state.status === "error" });
}

// Errors are typed as their query function throws them: the API's `Errors` for the generated
// client's options.
export function useQuery<
	T = unknown,
	Key extends QueryKey = ReadonlyArray<unknown>,
	E = Error
>(options: Omit<UseQueryOptions<T, E, T, Key>, "placeholderData">): T;
export function useQuery<
	T = unknown,
	Key extends QueryKey = ReadonlyArray<unknown>,
	P = unknown,
	E = Error
>(options: { placeholderData: P } & Omit<UseQueryOptions<T, E, T, Key>, "placeholderData">): P | T;
export function useQuery<
	T = unknown,
	Key extends QueryKey = ReadonlyArray<unknown>,
	E = Error
>({
	queryKey,
	queryFn,
	placeholderData,
	enabled = true,
	...options
}: UseQueryOptions<T, E, T, Key>): unknown {
	useDebugValue(queryKey);

	if (!enabled && placeholderData === undefined)
		throw new Error(`useQuery(${queryKey}) called without placeholderData while disabled. This will permanently suspend the component.`);

	const prerenderPlaceholder = server && placeholderData !== undefined;

	const result = _useQuery({
		queryKey,
		queryFn,
		placeholderData,
		enabled: enabled && !prerenderPlaceholder,
		...options
	}, queryClient);

	if (prerenderPlaceholder) return placeholderData as T;

	// Placeholder data counts, so a query with a placeholder never suspends.
	if (result.data !== undefined) return result.data;
	if (result.isError) throw result.error;

	// Switching a mounted component to a query that already failed reports it as loading, and
	// fetching it here would suspend, fail and start over without end.
	const state = queryCache.get<T, E>(hashKey(queryKey))?.state;
	if (state?.status === "error") throw state.error;

	// Suspend until the fetch settles, as useSuspenseQuery does; a failure is
	// thrown from the next render, as above.
	throw queryClient.fetchQuery({ queryKey, queryFn, ...options }).catch(() => {});
}

const emptyQueryState = {};

export function useQueryState<T>(queryKey: QueryKey): Partial<QueryState<T>> {
	const queryHash = hashKey(queryKey);

	// Read through the cache on every render, so a changed key doesn't keep
	// serving the previous query's state until the new one happens to emit.
	return useSyncExternalStore(
		(onChange) => queryCache.subscribe(({ query }) => {
			if (query.queryHash === queryHash) onChange();
		}),
		() => queryCache.get<T>(queryHash)?.state
	) || emptyQueryState;
}

export function useMutation<T = unknown, Variables = void, Context = unknown, TError = Error>({
	mutationKey,
	onSuccess,
	...options
}: UseMutationOptions<T, TError, Variables, Context>) {
	useDebugValue(mutationKey);

	return _useMutation({
		...options,
		mutationKey,
		scope: mutationKey
			? {
					// We're using the `mutationKey` as the scope to ensure that all
					// mutations with the same key are sent sequentially.
					id: hashKey(mutationKey),
				}
			: undefined,
		onSuccess: (data, variables, onMutateResult, context) => {
			if (mutationKey && data !== undefined)
				mutate(mutationKey, data);

			return onSuccess?.(data, variables, onMutateResult, context);
		},
	}, queryClient);
}

/**
 * @see https://tanstack.com/query/v5/docs/reference/QueryClient/#queryclientsetquerydata
 */
export async function mutate<T>(queryKey: QueryKey, data: Dispatch<T> | T) {
	await queryClient.cancelQueries({ queryKey });

	queryClient.setQueryData<T>(queryKey, (previous) => {
		const newData = typeof data === "function" ? (data as any)(previous) : data;
		log("%s(%o) => %o", mutate.name, queryKey, newData);

		return newData;
	});
}

/**
 * @see https://tanstack.com/query/v5/docs/reference/QueryClient/#queryclientinvalidatequeries
 */
export const invalidate = queryClient.invalidateQueries.bind(queryClient);

/**
 * @see https://tanstack.com/query/v5/docs/reference/QueryClient/#queryclientprefetchquery
 */
export const preload = queryClient.prefetchQuery.bind(queryClient);

export function QueryProvider({ children }: PropsWithChildren) {
	return (
		<QueryClientProvider client={queryClient}>
			{children}
		</QueryClientProvider>
	);
}

export { useInfiniteQuery } from "@tanstack/react-query";
