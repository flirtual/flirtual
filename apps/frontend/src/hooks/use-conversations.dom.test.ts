import { afterEach, expect, it, vi } from "vitest";

// The conversation list reaches the app's build-time constants through its imports.
vi.stubGlobal("__COMMIT_ID__", "0000000");
vi.stubEnv("SSR", false);
vi.stubEnv("VITE_ORIGIN", "https://flirtual.test");
vi.stubEnv("VITE_API_URL", "https://api.flirtual.test/v1/");
vi.stubEnv("VITE_BRAND_ASSET_DOMAIN", "flirtual.test");
vi.stubEnv("VITE_BRAND_REPOSITORY_URL", "https://github.com/flirtual/flirtual");

const request = vi.fn<typeof fetch>();
vi.stubGlobal("fetch", request);

const { configureApiClient } = await import("@flirtual/api-client");
const { queryClient } = await import("~/query");
const { preloadConversations } = await import("./use-conversations");

configureApiClient({ origin: "https://api.flirtual.test" });

afterEach(() => queryClient.clear());

// Links preload on hover, so asking again after a failure repeats it for as long as the pointer moves.
it("leaves a list that failed to load alone when preloading again", async () => {
	request.mockImplementation(async () => Response.json({ errors: [{ code: "no_such_input", fields: ["started"] }] }, { status: 400 }));

	await preloadConversations();
	expect(request).toHaveBeenCalledTimes(2);

	await preloadConversations();
	expect(request).toHaveBeenCalledTimes(2);
});
