import { isApiError } from "./errors";
import { apiFetch } from "./fetch";
import { client } from "./generated/client.gen";
import type { Errors } from "./generated/types.gen";
import { keepAppleConnectionAlive } from "./apple-keep-alive";

export interface ApiClientOptions {
	origin: string;
	// Calls the API with this bearer token, rather than as whoever is signed in to this browser.
	token?: string;
	// Called with every error the API answers with, whichever request it was for. That request's
	// caller gets the error once this is done.
	onError?: (error: Errors) => Promise<void> | void;
}

// Call once, as the app starts: every generated function, query option and mutation calls the API
// through the one generated `client`, which this sets up.
export function configureApiClient({ origin, token, onError }: ApiClientOptions) {
	client.setConfig({
		baseUrl: origin,
		fetch: apiFetch,
		...(token ? { headers: { authorization: `Bearer ${token}` } } : { credentials: "include" }),
	});

	client.interceptors.error.use(async (error) => {
		if (isApiError(error)) await onError?.(error);
		return error;
	});

	keepAppleConnectionAlive(origin);
}
