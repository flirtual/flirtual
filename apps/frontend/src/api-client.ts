import ms from "ms" with { type: "macro" };

import type { CreateClientConfig } from "~/generated/api/client.gen";
import type { Errors } from "~/generated/api/types.gen";
import { urls } from "~/urls";
import { newIdempotencyKey } from "~/utilities";

// Every request gives up after 30 seconds, and a write carries an idempotency key.
function apiFetch(input: RequestInfo | URL, init?: RequestInit): Promise<Response> {
	const request = new Request(input, init);
	const headers = new Headers(request.headers);
	if (request.method !== "GET") headers.set("idempotency-key", newIdempotencyKey());

	return fetch(new Request(request, {
		headers,
		signal: AbortSignal.any([request.signal, AbortSignal.timeout(ms("30s"))])
	}));
}

// The first error in an API error, which the generated client throws as the answer's body.
function firstApiError(reason: unknown): Errors["errors"][number] | undefined {
	if (typeof reason !== "object" || reason === null || !("errors" in reason)) return undefined;
	return (reason as Partial<Errors>).errors?.[0];
}

export const apiErrorCode = (reason: unknown) => firstApiError(reason)?.code;
export const apiErrorMessage = (reason: unknown) => firstApiError(reason)?.message;

// The generated API client's configuration, read by `src/generated/api/client.gen.ts`.
export const createClientConfig: CreateClientConfig = (config) => ({
	...config,
	baseUrl: new URL(urls.api).origin,
	credentials: "include",
	fetch: apiFetch,
	throwOnError: true
});

// An error the API answered with, as AshRest sends it; the generated client throws its body.
export function isApiError(reason: unknown): reason is Errors {
	return typeof reason === "object"
		&& reason !== null
		&& Array.isArray((reason as Partial<Errors>).errors);
}
