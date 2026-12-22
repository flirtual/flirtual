import { QueryClient } from "@tanstack/react-query";
import { afterEach, beforeEach, expect, it, vi } from "vitest";

import {
	configureApiClient,
	createChatToken,
	createSupportTicket,
	deleteUser,
	getConfig,
	signOut,
} from "./index";
import { getConfigOptions } from "./generated/@tanstack/react-query.gen";
import type { Errors } from "./index";

const config = { login_providers: ["email"] };
const deletion = { path: { user_id: "someone" }, body: { reason: "bad_matches" } };
const ticket = {
	email: "someone@example.com",
	name: "Someone",
	subject: "Help",
	description: "Help",
};
const lost = new TypeError("Load failed");

const refusal = (status: number, code: string) =>
	Response.json({ errors: [{ code, fields: [] }] }, { status });

const onError = vi.fn<(error: Errors) => Promise<void>>();
configureApiClient({ origin: "https://api.example", onError });

const fetch = vi.fn<(request: Request, init?: RequestInit) => Promise<Response>>();
const unanswered = (_: Request, { signal }: RequestInit = {}) =>
	new Promise<never>((_, reject) => {
		signal!.addEventListener("abort", () => reject(signal!.reason));
	});
const keys = () => fetch.mock.calls.map(([request]) => request.headers.get("idempotency-key"));

beforeEach(() => {
	vi.useFakeTimers();
	vi.stubGlobal("fetch", fetch.mockReset());
	vi.stubGlobal("navigator", { userAgent: "" });
	onError.mockReset();
	// Node's runs on a clock that fake timers don't control.
	vi.spyOn(AbortSignal, "timeout").mockImplementation((milliseconds) => {
		const controller = new AbortController();
		setTimeout(() => controller.abort(new DOMException("", "TimeoutError")), milliseconds);
		return controller.signal;
	});
});

afterEach(() => {
	vi.useRealTimers();
	vi.unstubAllGlobals();
	vi.restoreAllMocks();
});

it("asks again past the cache when an answer comes without its body", async () => {
	fetch.mockResolvedValueOnce(new Response("")).mockResolvedValueOnce(Response.json(config));

	const answered = getConfig();
	await vi.runAllTimersAsync();

	expect((await answered).data).toEqual(config);
	expect(fetch.mock.calls.map(([, init]) => init?.cache)).toEqual([undefined, "reload"]);
});

it("fails when the body is missing again", async () => {
	fetch.mockImplementation(async () => new Response(""));

	const failed = expect(getConfig()).rejects.toThrow("without a body");
	await vi.runAllTimersAsync();
	await failed;

	expect(fetch).toHaveBeenCalledTimes(2);
});

it("doesn't resend a write that answered without its body", async () => {
	fetch.mockImplementation(async () => new Response(""));

	await expect(createChatToken()).rejects.toThrow("without a body");
	expect(fetch).toHaveBeenCalledTimes(1);
});

it("accepts a 204", async () => {
	fetch.mockResolvedValueOnce(new Response(null, { status: 204 }));

	expect((await signOut()).response.status).toBe(204);
});

it("resends a lost write under the same key until the first attempt is done", async () => {
	fetch
		.mockRejectedValueOnce(lost)
		.mockResolvedValueOnce(refusal(409, "request_in_progress"))
		.mockImplementationOnce(async (request) => Response.json(await request.json()));

	const deleted = deleteUser(deletion);
	await vi.runAllTimersAsync();

	expect((await deleted).data).toEqual(deletion.body);
	expect(fetch).toHaveBeenCalledTimes(3);
	expect(new Set(keys()).size).toBe(1);
});

it("waits for the first attempt when the browser itself resent the write", async () => {
	fetch
		.mockResolvedValueOnce(refusal(409, "request_in_progress"))
		.mockResolvedValueOnce(new Response(null, { status: 204 }));

	const deleted = deleteUser(deletion);
	await vi.runAllTimersAsync();

	expect((await deleted).response.status).toBe(204);
});

it("resends a write that got no answer in 15 seconds", async () => {
	fetch
		.mockImplementationOnce(unanswered)
		.mockResolvedValueOnce(new Response(null, { status: 204 }));

	const deleted = deleteUser(deletion);
	await vi.advanceTimersByTimeAsync(14_000);
	expect(fetch).toHaveBeenCalledTimes(1);

	await vi.advanceTimersByTimeAsync(2000);
	expect((await deleted).response.status).toBe(204);
});

it("gives up on an unanswered request after 30 seconds", async () => {
	fetch.mockImplementation(unanswered);

	const failed = expect(getConfig()).rejects.toMatchObject({ name: "TimeoutError" });
	await vi.advanceTimersByTimeAsync(30_000);
	await failed;
});

it("resends a lost write only once", async () => {
	fetch.mockRejectedValue(lost);

	await expect(deleteUser(deletion)).rejects.toThrow("Load failed");
	expect(fetch).toHaveBeenCalledTimes(2);
});

it("gives each write its own key", async () => {
	fetch.mockImplementation(async () => new Response(null, { status: 204 }));

	await signOut();
	await signOut();
	expect(new Set(keys()).size).toBe(2);
});

it("doesn't resend a refused write", async () => {
	fetch.mockResolvedValueOnce(refusal(409, "request_completed"));

	await expect(signOut()).rejects.toMatchObject({ errors: [{ code: "request_completed" }] });
	expect(fetch).toHaveBeenCalledTimes(1);
});

it("doesn't resend a lost upload", async () => {
	fetch.mockRejectedValueOnce(lost);

	await expect(createSupportTicket({ body: ticket })).rejects.toThrow("Load failed");
	expect(fetch).toHaveBeenCalledTimes(1);
});

it("doesn't resend a write its caller cancelled", async () => {
	const caller = new AbortController();
	fetch.mockImplementationOnce(async () => {
		caller.abort();
		throw caller.signal.reason;
	});

	await expect(signOut({ signal: caller.signal })).rejects.toThrow("aborted");
	expect(fetch).toHaveBeenCalledTimes(1);
});

it("reports what the API refused before the caller finds out", async () => {
	const order: string[] = [];
	onError.mockImplementation(async ({ errors }) => {
		await Promise.resolve();
		order.push(errors[0]!.code);
	});
	fetch.mockResolvedValueOnce(refusal(403, "forbidden")).mockRejectedValueOnce(lost);

	await getConfig().catch(() => order.push("caller"));
	await getConfig().catch(() => order.push("lost"));
	expect(order).toEqual(["forbidden", "caller", "lost"]);
});

// Catches: the generated query keys' own origin replacing the client's, sending queries to the page's.
it("sends generated queries to the client's origin", async () => {
	fetch.mockResolvedValueOnce(Response.json(config));

	const answered = new QueryClient().fetchQuery(getConfigOptions());
	await vi.runAllTimersAsync();

	expect(await answered).toEqual(config);
	expect(fetch.mock.calls[0]![0].url).toBe("https://api.example/v2/config");
});

// Catches: a deletion the API is still running may be reported as failed.
it("waits up to two minutes for a write the API is still running", async () => {
	const started = Date.now();
	fetch.mockImplementation((request, init) => {
		if (fetch.mock.calls.length === 1) return unanswered(request, init);
		if (fetch.mock.calls.length === 5) return Promise.reject(lost);
		return Promise.resolve(
			Date.now() - started < 100_000
				? refusal(409, "request_in_progress")
				: new Response(null, { status: 204 }),
		);
	});

	const deleted = deleteUser(deletion);
	await vi.runAllTimersAsync();

	expect((await deleted).response.status).toBe(204);
	expect(new Set(keys()).size).toBe(1);
});

it("stops waiting for a write that is still running after two minutes", async () => {
	fetch.mockImplementation(async () => refusal(409, "request_in_progress"));

	const failed = expect(deleteUser(deletion)).rejects.toMatchObject({
		errors: [{ code: "request_in_progress" }],
	});
	await vi.advanceTimersByTimeAsync(121_000);
	await failed;
});
