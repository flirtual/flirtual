import { dismissPreferences } from "@flirtual/api-client";
import type { Session } from "~/api/auth";
import { mutate, sessionKey } from "~/query";

import { useSession } from "./use-session";

export function useDismissed(key: string): [boolean, () => Promise<void>] {
	const { user } = useSession();
	const dismissed = user.preferences?.dismissed ?? [];
	const isDismissed = dismissed.includes(key);

	const dismiss = async () => {
		if (isDismissed) return;

		const { data: preferences } = await dismissPreferences({
			path: { user_id: user.id },
			body: { key },
			throwOnError: true
		});

		await mutate<Session>(
			sessionKey(),
			(session) => session && {
				...session,
				user: {
					...session.user,
					preferences: session.user.preferences && { ...session.user.preferences, dismissed: preferences.dismissed }
				}
			}
		);
	};

	return [isDismissed, dismiss];
}
