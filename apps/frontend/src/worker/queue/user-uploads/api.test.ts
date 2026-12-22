import { afterEach, expect, it, vi } from "vitest";

import { updateVariants } from "./api";

afterEach(() => vi.unstubAllGlobals());

const variants = { originalFile: "original", externalId: "external", blurId: "blur", blurhash: null };

// Catches: the client using a `fetch` option Cloudflare's runtime refuses, or leaving out the token.
it("reports variants to the API as the media pipeline", async () => {
	const requests: Array<Request> = [];
	vi.stubGlobal("fetch", async (request: Request) => {
		requests.push(request);
		return new Response(null, { status: 204 });
	});

	await updateVariants(variants);

	expect(requests).toHaveLength(1);
	expect(requests[0]!.url).toMatch(/^https:\/\/api\.example\/v2\//);
	expect(requests[0]!.headers.get("authorization")).toBe("Bearer test");
	expect(await requests[0]!.json()).toEqual({
		original_file: "original",
		external_id: "external",
		blur_id: "blur",
		blur_hash: null
	});
});
