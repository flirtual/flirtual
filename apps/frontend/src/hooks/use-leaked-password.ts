import type { Session } from "~/api/user";

import { usePreferences } from "./use-preferences";

// The session says whether it was signed in to with a leaked password; dismissing the warning
// is remembered on this device, against the session it was shown for.
const key = "leaked_password_dismissed";

export function useLeakedPassword(session: Pick<Session, "id" | "leaked_password">) {
	const [dismissedFor, setDismissedFor] = usePreferences<string | null>(key, null);

	return [!!session.leaked_password && dismissedFor !== session.id, () => setDismissedFor(session.id)] as const;
}
