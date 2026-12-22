import { apiErrorCode } from "./errors";

// In milliseconds.
const timeout = 30_000;
const resendAfter = 15_000;
const retryDelay = 1000;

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
	const attempt = (signal: AbortSignal) => fetch(request.clone() as Request, { signal });

	const firstTimeout = AbortSignal.timeout(resendAfter);
	let response = await attempt(AbortSignal.any([signal, firstTimeout])).catch((reason) => {
		// `fetch` rejects with a `TypeError` when the network fails.
		const lost = firstTimeout.aborted || reason instanceof TypeError;
		if (!lost) throw reason;
		return attempt(signal);
	});

	while (await isFirstAttemptRunning(response)) {
		await new Promise((resolve) => setTimeout(resolve, retryDelay));
		response = await attempt(signal);
	}
	return response;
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
