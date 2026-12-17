import { isApiError } from "@flirtual/api-client";
import { urls } from "~/urls";

const safeMethods = new Set(["GET", "HEAD", "OPTIONS"]);

// Signing in again is right whether or not the first attempt went through.
const signIns = new Set([
	"POST /v2/auth/email-confirmation/confirm",
	"POST /v2/auth/magic-link",
	"POST /v2/auth/passkey",
	"POST /v2/auth/password",
	"POST /v2/auth/password-reset/confirm",
	"POST /v2/auth/password/verify",
	"POST /v2/auth/phone/sign-in",
	"POST /v2/auth/provider",
	"POST /v2/auth/sign-up"
]);

// Their callers don't depend on how it ended, or check what happened.
const unchecked = [/^DELETE \/v2\/session$/, /^POST \/v2\/users\/[^/]+\/passkeys$/];

const pollInterval = 1000;

// Sends a request, and a write once more if a dropped connection (see keep-alive.ts) lost it;
// `URLSession` only retries GETs. The API replays a repeated `idempotency-key`, so a retry can't
// apply a write twice. It doesn't replay a multipart body, so that isn't retried.
export async function sendRetryingLostWrite(request: Request, attemptTimeout: number): Promise<Response> {
	if (safeMethods.has(request.method) || request.headers.get("content-type")?.startsWith("multipart/"))
		return fetch(request);

	const retry = request.clone();

	// Cleared once headers arrive, so it never cuts off a body.
	const attempt = new AbortController();
	const timer = setTimeout(() => attempt.abort(), attemptTimeout);

	try {
		return await fetch(request, { signal: AbortSignal.any([request.signal, attempt.signal]) });
	}
	catch (reason) {
		if (request.signal.aborted || (!attempt.signal.aborted && !(reason instanceof TypeError)))
			throw reason;

		const response = await untilAnswered(retry);
		if (response.status !== 409 || !(await isError(response, "request_completed"))) return response;

		return sessionLost(retry, response);
	}
	finally {
		clearTimeout(timer);
	}
}

async function untilAnswered(request: Request) {
	for (;;) {
		const response = await fetch(request.clone());
		if (response.status !== 409 || !response.headers.has("retry-after")) return response;
		void response.body?.cancel();

		await new Promise((resolve) => setTimeout(resolve, pollInterval));
		request.signal.throwIfAborted();
	}
}

async function isError(response: Response, code: string) {
	const body: unknown = await response.clone().json().catch(() => null);
	return isApiError(body) && body.errors.some((error) => error.code === code);
}

// The first attempt changed the session, but its response and cookie were lost.
async function sessionLost(request: Request, response: Response): Promise<Response> {
	const route = `${request.method} ${new URL(request.url).pathname}`;
	if (unchecked.some((pattern) => pattern.test(route))) return response;

	if (signIns.has(route)) {
		const login = new URL(location.pathname.endsWith(urls.login()) ? location.href : urls.login(), location.href);
		login.searchParams.set("error", "request_completed");
		location.assign(login);
	}
	else {
		location.reload();
	}

	return new Promise<never>(() => {});
}
