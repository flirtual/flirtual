import ms from "ms" with { type: "macro" };

import { client } from "~/const";
import type { CreateClientConfig } from "~/generated/api/client.gen";
import type { Errors } from "~/generated/api/types.gen";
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
	const body = await response.clone().json().catch(() => null) as Errors | null;
	const codes = body?.errors?.map(({ code }) => code) ?? [];

	if (codes.includes("warning_unacknowledged")) refreshModeratorMessage();

	if (codes.includes("account_banned") && client && !location.pathname.endsWith(urls.banned)) {
		location.href = urls.banned;
		return new Promise<never>(() => {});
	}
}

// An error the API answered with, as AshRest sends it; the generated client throws its body.
export function isApiError(reason: unknown): reason is Errors {
	return typeof reason === "object"
		&& reason !== null
		&& Array.isArray((reason as Partial<Errors>).errors);
}

// The first error the API answered with: its `code` names a translation under `errors.`, and
// its `message` is English.
export const apiError = (reason: unknown) => isApiError(reason) ? reason.errors[0] : undefined;

export const apiErrorCode = (reason: unknown) => apiError(reason)?.code;
export const apiErrorMessage = (reason: unknown) => apiError(reason)?.message;

// The generated API client's configuration, read by `src/generated/api/client.gen.ts`.
export const createClientConfig: CreateClientConfig = (config) => ({
	...config,
	baseUrl: new URL(urls.api).origin,
	credentials: "include",
	fetch: apiFetch
});
