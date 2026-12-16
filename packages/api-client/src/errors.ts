import type { Errors } from "./generated/types.gen";

// An error the API answered with, as AshRest sends it; the generated client throws its body.
export function isApiError(reason: unknown): reason is Errors {
	return (
		typeof reason === "object" &&
		reason !== null &&
		Array.isArray((reason as Partial<Errors>).errors)
	);
}

// The first error the API answered with: its `code` names a translation under `errors.`, and
// its `message` is English.
export const apiError = (reason: unknown) => (isApiError(reason) ? reason.errors[0] : undefined);

export const apiErrorCode = (reason: unknown) => apiError(reason)?.code;
export const apiErrorMessage = (reason: unknown) => apiError(reason)?.message;
