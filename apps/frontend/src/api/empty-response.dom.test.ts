import { afterEach, expect, it, vi } from "vitest";

import { client, getConfig } from "@flirtual/api-client";

import { fetchWithBody } from "./empty-response";

const config = { login_providers: ["email"] };

function answer(...responses: Array<Response>) {
	const fetch = vi.fn<(request: Request) => Promise<Response>>();
	for (const response of responses) fetch.mockResolvedValueOnce(response);
	return fetch;
}

afterEach(() => client.setConfig({ fetch: undefined }));

it("asks again past the cache when an answer comes without its body", async () => {
	const fetch = answer(new Response(""), Response.json(config));
	client.setConfig({ baseUrl: "https://api.flirtual.test", fetch: (input) => fetchWithBody(input as Request, fetch) });

	expect((await getConfig()).data).toEqual(config);
	expect(fetch).toHaveBeenCalledTimes(2);
	expect(fetch.mock.calls[1]![0].cache).toBe("reload");
});

it("fails when the body is missing again", async () => {
	const fetch = answer(new Response(""), new Response(""));
	client.setConfig({ baseUrl: "https://api.flirtual.test", fetch: (input) => fetchWithBody(input as Request, fetch) });

	await expect(getConfig()).rejects.toThrow("without a body");
});

it("never sends a write again", async () => {
	const fetch = answer(new Response(""));

	await expect(fetchWithBody(new Request("https://api.flirtual.test/", { method: "POST" }), fetch)).rejects.toThrow("without a body");
	expect(fetch).toHaveBeenCalledTimes(1);
});

it("leaves 204s and errors alone", async () => {
	const request = new Request("https://api.flirtual.test/");

	expect((await fetchWithBody(request, answer(new Response(null, { status: 204 })))).status).toBe(204);
	expect((await fetchWithBody(request, answer(new Response("", { status: 502 })))).status).toBe(502);
});
