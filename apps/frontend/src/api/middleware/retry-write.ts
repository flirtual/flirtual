import type { ConfiguredMiddleware } from "wretch";

import { urls } from "~/urls";

const safeMethods = new Set(["GET", "HEAD", "OPTIONS"]);

// Logging in again is right whether or not the first attempt went through.
const logins = new Set([
	"POST auth/magic",
	"POST auth/passkey/authenticate",
	"POST auth/verification",
	"POST connections/grant",
	"POST session",
	"POST session/phone/verify",
	"POST users"
]);

// Their callers check what happened.
const checked = new Set(["DELETE session", "POST auth/passkey"]);

const pollInterval = 1000;

// Retries a write lost to a dropped connection (see keep-alive.ts); `URLSession` only retries GETs.
// The API replays a repeated `idempotency-key`, so a retry can't apply a write twice.
export function retryWrite(attemptTimeout: number): ConfiguredMiddleware {
	return (next) => async (url, options) => {
		const method = options.method?.toUpperCase() ?? "GET";
		if (safeMethods.has(method) || !replayable(options.body)) return next(url, options);

		// Cleared once headers arrive, so it never cuts off a body.
		const attempt = new AbortController();
		const timer = setTimeout(() => attempt.abort(), attemptTimeout);

		try {
			return await next(url, {
				...options,
				signal: options.signal ? AbortSignal.any([options.signal, attempt.signal]) : attempt.signal
			});
		}
		catch (reason) {
			if (options.signal?.aborted || (!attempt.signal.aborted && !(reason instanceof TypeError)))
				throw reason;

			const response = await untilAnswered(() => next(url, options), options.signal);
			if (response.status !== 409 || !(await isError(response, "request_completed"))) return response;

			return sessionLost(`${method} ${path(url)}`, response);
		}
		finally {
			clearTimeout(timer);
		}
	};
}

async function untilAnswered(send: () => Promise<Response>, signal?: AbortSignal | null) {
	for (;;) {
		const response = await send();
		if (response.status !== 409 || !response.headers.has("retry-after")) return response;
		void response.body?.cancel();

		await new Promise((resolve) => setTimeout(resolve, pollInterval));
		signal?.throwIfAborted();
	}
}

async function isError(response: Response, error: string) {
	const json = await response.clone().json().catch(() => null) as { error?: string } | null;
	return json?.error === error;
}

// The first attempt changed the session, but its response and cookie were lost.
async function sessionLost(request: string, response: Response): Promise<Response> {
	if (checked.has(request)) return response;

	if (logins.has(request)) {
		const login = new URL(location.pathname.endsWith(urls.login()) ? location.href : urls.login(), location.href);
		login.searchParams.set("error", "request_completed");
		location.assign(login);
	}
	else {
		location.reload();
	}

	return new Promise<never>(() => {});
}

function path(url: string) {
	return new URL(url).pathname.slice(new URL(urls.api).pathname.length).replace(/\/$/, "");
}

function replayable(body: unknown) {
	return body === undefined || body === null || typeof body === "string";
}
