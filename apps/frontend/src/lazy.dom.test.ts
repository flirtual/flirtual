import { afterEach, beforeEach, expect, it, vi } from "vitest";

vi.stubGlobal("__COMMIT_ID__", "0000000");
vi.stubEnv("VITE_ORIGIN", "https://flirtual.test");
vi.stubEnv("VITE_API_URL", "https://api.flirtual.test/v1/");
vi.stubEnv("VITE_BRAND_ASSET_DOMAIN", "flirtual.test");
vi.stubEnv("VITE_BRAND_REPOSITORY_URL", "https://github.com/flirtual/flirtual");

const { loadWithRetry } = await import("./lazy");

beforeEach(() => void vi.useFakeTimers());
afterEach(() => void vi.useRealTimers());

it("loads again after a dropped request", async () => {
	const load = vi.fn<() => Promise<string>>()
		.mockRejectedValueOnce(new Error("Unable to preload CSS for /static/a.css"))
		.mockResolvedValue("component");

	const loaded = loadWithRetry(load);
	await vi.runAllTimersAsync();

	await expect(loaded).resolves.toBe("component");
	expect(load).toHaveBeenCalledTimes(2);
});

it("gives up with the last failure", async () => {
	const load = vi.fn(() => Promise.reject(new Error("offline")));

	const loaded = expect(loadWithRetry(load)).rejects.toThrow("offline");
	await vi.runAllTimersAsync();

	await loaded;
	expect(load).toHaveBeenCalledTimes(3);
});
