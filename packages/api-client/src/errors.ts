import type { Errors } from "./generated/types.gen";

// An error the API answered with, as AshRest sends it; the generated client throws its body.
export function isApiError(reason: unknown): reason is Errors {
	return (
		typeof reason === "object" &&
		reason !== null &&
		Array.isArray((reason as Partial<Errors>).errors)
	);
}

// What the first error the API answered with is called; undefined for any other failure.
export const apiErrorCode = (reason: unknown) =>
	isApiError(reason) ? reason.errors[0]?.code : undefined;
