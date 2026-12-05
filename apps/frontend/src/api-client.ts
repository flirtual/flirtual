import type { TFunction } from "i18next";
import ms from "ms" with { type: "macro" };

import { apiError, client, isApiError } from "@flirtual/api-client";
import type { Errors } from "@flirtual/api-client";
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

// An error the API answered with, in the person's language, or in the API's English where its
// code has no translation.
export function errorText(t: TFunction, { code, message }: Errors["errors"][number]) {
	return t(`errors.${code}` as any, { defaultValue: message }) as string;
}

// The first error the API answered with, as `errorText`; undefined for any other failure.
export function apiErrorText(t: TFunction, reason: unknown): string | undefined {
	const error = apiError(reason);
	return error && errorText(t, error);
}
