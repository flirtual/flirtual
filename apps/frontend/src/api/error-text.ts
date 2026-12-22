import type { TFunction } from "i18next";

import type { Errors } from "@flirtual/api-client";
import { apiError } from "@flirtual/api-client";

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
