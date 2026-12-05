import ms from "ms" with { type: "macro" };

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
