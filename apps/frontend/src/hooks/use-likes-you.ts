import { useSuspenseInfiniteQuery } from "@tanstack/react-query";
import { useDeferredValue } from "react";

import { listLikes } from "@flirtual/api-client";
import type { ListLikesResponse } from "@flirtual/api-client";
import { getLikesPreviewOptions } from "@flirtual/api-client/react-query";
import type { LikesYouFilters } from "~/matchmaking";
import {
	invalidate,
	likesYouKey,
	queryClient,
	useQuery
} from "~/query";

export function preloadLikesYouPreview() {
	const options = getLikesPreviewOptions();

	if (queryClient.getQueryState(options.queryKey)) return;
	return queryClient.prefetchQuery(options);
}

export function useLikesYouPreview() {
	const { queryKey, queryFn } = getLikesPreviewOptions();
	return useQuery({ queryKey, queryFn });
}

export type LikesYouPage = ListLikesResponse;

function likesYouOptions(filters: LikesYouFilters = {}) {
	return {
		queryKey: likesYouKey(filters),
		queryFn: async ({ pageParam, signal }: { pageParam: number; signal: AbortSignal }) =>
			(await listLikes({ query: { ...filters, offset: pageParam }, signal, throwOnError: true })).data,
		initialPageParam: 0,
		// Answered likes leave the list on both sides, so the next page starts after the ones
		// still held, not after the ones fetched.
		getNextPageParam: (last: LikesYouPage, pages: Array<LikesYouPage>) =>
			last.has_more ? pages.reduce((count, page) => count + page.results.length, 0) : undefined
	};
}

export function preloadLikesYou(filters?: LikesYouFilters) {
	const options = likesYouOptions(filters);

	if (queryClient.getQueryState(options.queryKey)) return;
	return queryClient.prefetchInfiniteQuery(options);
}

export function useLikesYou(filters?: LikesYouFilters) {
	const options = likesYouOptions(filters);
	const deferredQueryKey = useDeferredValue(options.queryKey);

	const { data, fetchNextPage, hasNextPage } = useSuspenseInfiniteQuery({
		...options,
		queryKey: deferredQueryKey
	});

	return {
		data: data.pages,
		loadMore: fetchNextPage,
		hasMore: hasNextPage,
		invalidate: () => invalidate({ queryKey: likesYouKey() })
	};
}
