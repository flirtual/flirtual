import ms from "ms" with { type: "macro" };

import type { Errors } from "~/generated/api";
import type { CreateClientConfig } from "~/generated/api/client.gen";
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

// The generated API client's configuration, read by `src/generated/api/client.gen.ts`.
export const createClientConfig: CreateClientConfig = (config) => ({
	...config,
	baseUrl: new URL(urls.api).origin,
	credentials: "include",
	fetch: apiFetch,
	throwOnError: true
});

function isRestError(reason: unknown): reason is Errors {
	return typeof reason === "object"
		&& reason !== null
		&& "errors" in reason
		&& Array.isArray(reason.errors);
}

// The first error a generated call threw, as the API describes it: its `code` names a
// translation under `errors.`, and its `message` is English.
export function restError(reason: unknown): Errors["errors"][number] | undefined {
	return isRestError(reason) ? reason.errors[0] : undefined;
}

export function restErrorMessage(reason: unknown): string | undefined {
	return restError(reason)?.message;
}
