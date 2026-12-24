import { queryClient } from "~/query";

function hold<T>(queryKey: ReadonlyArray<unknown>, change: (data: T | undefined) => T | undefined, updatedAt?: number) {
	let applied: T | undefined;

	const apply = () => {
		const data = queryClient.getQueryData<T>(queryKey);
		if (applied !== undefined && data === applied) return;
		const changed = change(data);
		if (changed !== undefined) applied = queryClient.setQueryData<T>(queryKey, changed, { updatedAt });
	};

	apply();
	const hash = JSON.stringify(queryKey);
	return queryClient.getQueryCache().subscribe(({ type, query }) => {
		if (type === "updated" && JSON.stringify(query.queryKey) === hash) queueMicrotask(apply);
	});
}

// Shows changed data in place of what the API sends, until released.
export function holdQuery<T>(queryKey: ReadonlyArray<unknown>, change: (data: T) => T) {
	const release = hold<T>(queryKey, (data) => data ? change(data) : undefined);

	return () => {
		release();
		void queryClient.invalidateQueries({ queryKey, exact: true });
	};
}

// Shows data the API doesn't have. It never goes stale, so nothing asks the API for it.
export function holdData<T>(queryKey: ReadonlyArray<unknown>, data: T) {
	return hold<T>(queryKey, () => data, Number.POSITIVE_INFINITY);
}

// Shows data in place of the API's, needing no answer from it, until released.
export function replaceQuery<T>(queryKey: ReadonlyArray<unknown>, data: T) {
	const release = holdData(queryKey, data);

	return () => {
		release();
		void queryClient.invalidateQueries({ queryKey, exact: true });
	};
}
