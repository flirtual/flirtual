import ms from "ms" with { type: "macro" };

import { apiErrorCode, deleteUser } from "@flirtual/api-client";
import type { DeleteUserData } from "@flirtual/api-client";
import { newIdempotencyKey } from "~/utilities";

// Deleting the account ends the session, so retries must reuse the key to avoid a 401.
// Stop before 3 minutes, when the API would run the deletion again.
export async function deleteAccount(options: Pick<DeleteUserData, "body" | "path">): Promise<void> {
	const headers = { "idempotency-key": newIdempotencyKey() };
	const deadline = Date.now() + ms("2m");

	for (;;) {
		try {
			await deleteUser({ ...options, headers });
			return;
		}
		catch (reason) {
			const code = apiErrorCode(reason);
			if ((code !== undefined && code !== "request_in_progress") || Date.now() >= deadline) throw reason;
		}

		await new Promise((resolve) => setTimeout(resolve, ms("1s")));
	}
}
