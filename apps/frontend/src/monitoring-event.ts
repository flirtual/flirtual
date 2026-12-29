import type { ErrorEvent, EventHint } from "@sentry/react-router";

import { isApiError } from "@flirtual/api-client";

// The generated client throws the API's answer as is, a plain object, which Sentry would title
// "Object captured as exception with keys: errors" and group with every other one. Name it by
// its error codes instead.
export function nameApiError(event: ErrorEvent, { originalException }: EventHint): ErrorEvent {
	if (!isApiError(originalException)) return event;

	const codes = [...new Set(originalException.errors.map(({ code }) => code ?? "unknown"))].sort();
	const exception = event.exception?.values?.[0];
	if (codes.length === 0 || !exception) return event;

	exception.type = "ApiError";
	exception.value = codes.join(", ");
	event.fingerprint = ["{{ default }}", "ApiError", ...codes];

	return event;
}
