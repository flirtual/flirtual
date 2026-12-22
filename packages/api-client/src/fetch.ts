import { apiErrorCode } from "./errors";

// In milliseconds.
const timeout = 30_000;
const resendAfter = 15_000;
const retryDelay = 1000;
// How long a write may take while the API says it is still running it.
const runningTimeout = 120_000;

// `fetch` for the API: it gives up after `timeout`, and recovers from a response lost on the way.
export const apiFetch: typeof fetch = async (input, init) => {
	const request = new Request(input, init);
	const signal = AbortSignal.any([request.signal, AbortSignal.timeout(timeout)]);

	if (request.method !== "GET") return withBody(await write(request, signal));

	const response = await fetch(request.clone() as Request, { signal });
	if (await hasBody(response)) return response;

	// iOS can hand over a 200 without its body, and cache it, so ask again past the cache.
	// https://bugs.webkit.org/show_bug.cgi?id=329889 is the closest report.
	return withBody(await fetch(request, { cache: "reload", signal }));
};

// The API answers a repeated `idempotency-key` with the first attempt's response, so a write whose
// response was lost is sent again without applying twice.
async function write(request: Request, signal: AbortSignal): Promise<Response> {
	// The API doesn't replay uploads.
	if (request.headers.get("content-type")?.startsWith("multipart/"))
		return fetch(request, { signal });

	request.headers.set("idempotency-key", crypto.randomUUID());
	const started = Date.now();

	let response =
		(await sendUnlessLost(request)) ?? (await fetch(request.clone() as Request, { signal }));
	while (Date.now() - started < runningTimeout && (await isFirstAttemptRunning(response))) {
		await new Promise((resolve) => setTimeout(resolve, retryDelay));
		response = (await sendUnlessLost(request)) ?? response;
	}
	return response;
}

// Undefined when the network lost the request or its response.
async function sendUnlessLost(request: Request): Promise<Response | undefined> {
	const timedOut = AbortSignal.timeout(resendAfter);
	try {
		const signal = AbortSignal.any([request.signal, timedOut]);
		return await fetch(request.clone() as Request, { signal });
	} catch (reason) {
		// `fetch` rejects with a `TypeError` when the network fails.
		const lost = timedOut.aborted || reason instanceof TypeError;
		if (request.signal.aborted || !lost) throw reason;
	}
}

async function isFirstAttemptRunning(response: Response): Promise<boolean> {
	if (response.status !== 409) return false;

	const body: unknown = await response
		.clone()
		.json()
		.catch(() => undefined);
	return apiErrorCode(body) === "request_in_progress";
}

async function hasBody(response: Response): Promise<boolean> {
	return !response.ok || response.status === 204 || (await response.clone().text()) !== "";
}

async function withBody(response: Response): Promise<Response> {
	if (await hasBody(response)) return response;
	throw new Error("The API answered without a body");
}
