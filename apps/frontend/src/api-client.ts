import ms from "ms" with { type: "macro" };

import { client, isApiError } from "@flirtual/api-client";
import { client as isClient } from "~/const";
import { refreshModeratorMessage } from "~/hooks/use-moderator-message-refresh";
import { urls } from "~/urls";
import { newIdempotencyKey } from "~/utilities";

// Every request gives up after 30 seconds, and a write carries an idempotency key.
async function apiFetch(input: RequestInfo | URL, init?: RequestInit): Promise<Response> {
	const request = new Request(input, init);
	const headers = new Headers(request.headers);
	if (request.method !== "GET") headers.set("idempotency-key", newIdempotencyKey());

	const response = await fetch(new Request(request, {
		headers,
		signal: AbortSignal.any([request.signal, AbortSignal.timeout(ms("30s"))])
	}));

	if (response.status === 403) await onForbidden(response);
	return response;
}

// A banned account is sent to the banned page, and an unacknowledged warning is shown again,
// whichever request found out.
async function onForbidden(response: Response): Promise<void> {
	const body: unknown = await response.clone().json().catch(() => null);
	const codes = isApiError(body) ? body.errors.map(({ code }) => code) : [];

	if (codes.includes("warning_unacknowledged")) refreshModeratorMessage();

	if (codes.includes("account_banned") && isClient && !location.pathname.endsWith(urls.banned)) {
		location.href = urls.banned;
		return new Promise<never>(() => {});
	}
}

client.setConfig({
	baseUrl: new URL(urls.api).origin,
	credentials: "include",
	fetch: apiFetch
});
