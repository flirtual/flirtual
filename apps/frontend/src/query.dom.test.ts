import { act, Component, createElement, Suspense } from "react";
import type { PropsWithChildren } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, expect, it, vi } from "vitest";

// query.tsx reaches the app's build-time constants through its imports.
vi.stubGlobal("__COMMIT_ID__", "0000000");
vi.stubEnv("SSR", false);
vi.stubEnv("VITE_ORIGIN", "https://flirtual.test");
vi.stubEnv("VITE_API_URL", "https://api.flirtual.test/v1/");
vi.stubEnv("VITE_BRAND_ASSET_DOMAIN", "flirtual.test");
vi.stubEnv("VITE_BRAND_REPOSITORY_URL", "https://github.com/flirtual/flirtual");
vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

const { evictErrors, queryClient, useQuery } = await import("./query");

class ErrorBoundary extends Component<PropsWithChildren, { error: Error | null }> {
	public override state = { error: null as Error | null };

	public static getDerivedStateFromError(error: Error) {
		return { error };
	}

	public override render() {
		return this.state.error ? `error: ${this.state.error.message}` : this.props.children;
	}
}

function deferred<T>() {
	let resolve!: (value: T) => void;
	let reject!: (reason: Error) => void;
	const promise = new Promise<T>((_resolve, _reject) => {
		resolve = _resolve;
		reject = _reject;
	});
	return { promise, resolve, reject };
}

async function render(Child: () => string) {
	const container = document.createElement("div");
	const root = createRoot(container);

	await act(async () => root.render(
		createElement(ErrorBoundary, null, createElement(Suspense, { fallback: "loading" }, createElement(Child)))
	));

	return container;
}

afterEach(() => queryClient.clear());

it("suspends until the query loads, then renders its data", async () => {
	const response = deferred<string>();
	const container = await render(() => useQuery({ queryKey: ["suspends"], queryFn: () => response.promise }));

	expect(container.textContent).toBe("loading");

	await act(async () => response.resolve("loaded"));
	await vi.waitFor(() => expect(container.textContent).toBe("loaded"));
});

it("renders placeholder data without suspending, then the loaded data", async () => {
	const response = deferred<string>();
	const container = await render(() => useQuery({
		queryKey: ["placeholder"],
		queryFn: () => response.promise,
		placeholderData: "placeholder"
	}));

	expect(container.textContent).toBe("placeholder");

	await act(async () => response.resolve("loaded"));
	await vi.waitFor(() => expect(container.textContent).toBe("loaded"));
});

it("throws a failed query's error to the nearest error boundary", async () => {
	const response = deferred<string>();
	const container = await render(() => useQuery({ queryKey: ["fails"], queryFn: () => response.promise, retry: false }));

	await act(async () => response.reject(new Error("unavailable")));
	await vi.waitFor(() => expect(container.textContent).toBe("error: unavailable"));
});

it("loads a query again after its cached error is evicted", async () => {
	const queryFunction = vi.fn<() => Promise<string>>()
		.mockRejectedValueOnce(new Error("deactivated"))
		.mockResolvedValue("loaded");
	const options = { queryKey: ["evicts"], queryFn: queryFunction, retry: false };
	queryClient.setQueryData(["kept"], "kept");
	await queryClient.prefetchQuery(options);

	expect((await render(() => useQuery(options))).textContent).toBe("error: deactivated");

	await evictErrors();
	const container = await render(() => useQuery(options));

	await vi.waitFor(() => expect(container.textContent).toBe("loaded"));
	expect(queryClient.getQueryData(["kept"])).toBe("kept");
});

it("throws the error of an already failed query a mounted component switches to", async () => {
	const queryFunction = vi.fn(async ({ queryKey: [, id] }: { queryKey: ReadonlyArray<string> }) => {
		if (id === "missing") throw new Error("unavailable");
		return "loaded";
	});
	const container = document.createElement("div");
	const root = createRoot(container);
	const Child = ({ id }: { id: string }) => useQuery({ queryKey: ["switches", id], queryFn: queryFunction, retry: false });
	const show = (id: string) => act(async () => root.render(
		createElement(ErrorBoundary, null, createElement(Suspense, { fallback: "loading" }, createElement(Child, { id })))
	));

	await show("found");
	await vi.waitFor(() => expect(container.textContent).toBe("loaded"));

	await show("missing");
	await vi.waitFor(() => expect(container.textContent).toBe("error: unavailable"));
	expect(queryFunction).toHaveBeenCalledTimes(2);
});
