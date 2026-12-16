import { InAppReview } from "@capacitor-community/in-app-review";
import ms from "ms" with { type: "macro" };
import { useEffect } from "react";

import { updateUserRatingPrompts } from "@flirtual/api-client";
import { useDevice } from "~/hooks/use-device";
import { useInterrupted } from "~/hooks/use-interruption";
import { useSession } from "~/hooks/use-session";

export function useRatingPrompt() {
	const { user: { id, rating_prompts: ratingPrompts, created_at: createdAt } } = useSession();
	const { native } = useDevice();
	const interrupted = useInterrupted();

	useEffect(() => {
		if (!native || interrupted) return;

		const monthsRegistered = Math.floor(
			(Date.now() - new Date(createdAt!).getTime()) / ms("30d")
		);

		if (
			(monthsRegistered >= 1 && ratingPrompts === 0)
			|| (monthsRegistered >= 3 && ratingPrompts === 1)
			|| (monthsRegistered >= 6 && ratingPrompts === 2)
		) {
			void InAppReview.requestReview();
			void updateUserRatingPrompts({
				path: { user_id: id },
				body: { rating_prompts: monthsRegistered >= 6 ? 3 : monthsRegistered >= 3 ? 2 : 1 }
			});
		}
	}, [id, ratingPrompts, createdAt, native, interrupted]);
}
