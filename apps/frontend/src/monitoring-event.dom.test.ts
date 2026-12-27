import type { ErrorEvent } from "@sentry/react-router";
import { expect, it } from "vitest";

import { nameApiError } from "./monitoring-event";

function event(): ErrorEvent {
	return {
		type: undefined,
		exception: { values: [{ type: "Error", value: "Object captured as exception with keys: errors" }] }
	};
}

it("names an API error by its codes, and groups by them", () => {
	const named = nameApiError(event(), {
		originalException: { errors: [{ code: "invalid_token" }, { code: "blocked" }, { code: "blocked" }] }
	});

	expect(named.exception?.values?.[0]).toMatchObject({ type: "ApiError", value: "blocked, invalid_token" });
	expect(named.fingerprint).toEqual(["{{ default }}", "ApiError", "blocked", "invalid_token"]);
});

it("leaves any other error alone", () => {
	expect(nameApiError(event(), { originalException: new Error("other") })).toEqual(event());
	expect(nameApiError(event(), {})).toEqual(event());
});
