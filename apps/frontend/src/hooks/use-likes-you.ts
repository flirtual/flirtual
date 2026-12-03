import { useSuspenseInfiniteQuery } from "@tanstack/react-query";
import { useDeferredValue } from "react";

import type { LikesYouFilters } from "~/api/matchmaking";
import { Matchmaking } from "~/api/matchmaking";
import {
	invalidate,
	likesYouKey,
	likesYouPreviewKey,
	queryClient,
	useQuery
} from "~/query";

export function preloadLikesYouPreview() {
	const queryKey = likesYouPreviewKey();

	if (queryClient.getQueryState(queryKey)) return;

	return queryClient.prefetchQuery({
		queryKey,
		queryFn: ({ signal }) => Matchmaking.likesYouPreview({ signal })
	});
}

export function useLikesYouPreview() {
	return useQuery({
		queryKey: likesYouPreviewKey(),
		queryFn: ({ signal }) => Matchmaking.likesYouPreview({ signal })
	});
}

function likesYouOptions(filters?: LikesYouFilters) {
	return {
		queryFn: ({ pageParam, signal }: { pageParam: string; signal: AbortSignal }) => Matchmaking.likesYou(pageParam, filters, { signal }),
		initialPageParam: undefined as unknown as string,
		getNextPageParam: ({ metadata: { next } }: Awaited<ReturnType<typeof Matchmaking.likesYou>>) => next,
		getPreviousPageParam: ({ metadata: { previous } }: Awaited<ReturnType<typeof Matchmaking.likesYou>>) => previous
	};
}

export function preloadLikesYou(filters?: LikesYouFilters) {
	const queryKey = likesYouKey(filters);

	if (queryClient.getQueryState(queryKey)) return;

	return queryClient.prefetchInfiniteQuery({ ...likesYouOptions(filters), queryKey });
}

export function useLikesYou(filters?: LikesYouFilters) {
	const queryKey = likesYouKey(filters);
	const deferredQueryKey = useDeferredValue(queryKey);

	const { data, fetchNextPage, hasNextPage } = useSuspenseInfiniteQuery({
		...likesYouOptions(filters),
		queryKey: deferredQueryKey
	});

	return {
		data: data.pages,
		loadMore: fetchNextPage,
		hasMore: hasNextPage,
		invalidate: () => invalidate({ queryKey: likesYouKey() })
	};
}
