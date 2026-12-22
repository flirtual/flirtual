import { afterEach, beforeEach, expect, it, vi } from "vitest";

import { client } from "@flirtual/api-client";

import { deleteAccount } from "./delete-account";

const options = { path: { user_id: "someone" }, body: { reason: "bad_matches" } };
const refusal = (status: number, code: string) => Response.json({ errors: [{ code, message: code, fields: [] }] }, { status });

const fetch = vi.fn<(request: Request) => Promise<Response>>();
const keys = () => new Set(fetch.mock.calls.map(([request]) => request.headers.get("idempotency-key")));

beforeEach(() => {
	vi.useFakeTimers();
	fetch.mockReset();
	client.setConfig({ baseUrl: "https://api.flirtual.test", fetch: (input) => fetch(input as Request) });
});

afterEach(() => {
	vi.useRealTimers();
	client.setConfig({ fetch: undefined });
});

it("asks with the same key until the deletion answers", async () => {
	fetch
		.mockRejectedValueOnce(new DOMException("timed out", "TimeoutError"))
		.mockResolvedValueOnce(refusal(409, "request_in_progress"))
		.mockResolvedValueOnce(new Response(null, { status: 204 }));

	const deleted = deleteAccount(options);
	await vi.runAllTimersAsync();
	await deleted;

	expect(fetch).toHaveBeenCalledTimes(3);
	expect(keys().size).toBe(1);
});

it.each([[401, "unauthenticated"], [503, "account_deletion_failed"]])("stops at a %i", async (status, code) => {
	fetch.mockResolvedValueOnce(refusal(status, code));

	await expect(deleteAccount(options)).rejects.toMatchObject({ errors: [{ code }] });
	expect(fetch).toHaveBeenCalledTimes(1);
});

it("gives up, without claiming anything, before the API would run it again", async () => {
	fetch.mockRejectedValue(new TypeError("Load failed"));

	const failed = expect(deleteAccount(options)).rejects.toThrow("Load failed");
	await vi.runAllTimersAsync();
	await failed;

	expect(keys().size).toBe(1);
});
