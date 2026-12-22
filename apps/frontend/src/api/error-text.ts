import type { TFunction } from "i18next";

// What to tell someone about an error the API answered with, by its code. One about a field says at
// least that its value was refused.
export function errorText(t: TFunction, code: string, aboutField = false) {
	return t([`errors.${code}`, aboutField ? "errors.invalid_input" : "errors.internal_server_error"] as any) as string;
}
