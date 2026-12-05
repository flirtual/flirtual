import { listReportsQueryKey, listUserModerationEventsQueryKey } from "@flirtual/api-client/react-query";
import { invalidate, userKey } from "~/query";

// After a moderation action on someone: their account, their moderation history, and the
// reports, which an action may settle.
export function standingChanged(userId: string) {
	return Promise.all([
		invalidate({ queryKey: userKey(userId) }),
		invalidate({ queryKey: listUserModerationEventsQueryKey({ path: { user_id: userId } }) }),
		invalidate({ queryKey: listReportsQueryKey() })
	]);
}
