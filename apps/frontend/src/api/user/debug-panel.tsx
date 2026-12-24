import { useDialKit } from "dialkit";
import { useEffect } from "react";
import type { FC } from "react";

import { UserStatuses } from "~/api/user";
import type { Session, UserBan, UserStatus } from "~/api/user";
import { panel, select, unchanged } from "~/components/debug/controls";
import { holdQuery } from "~/components/debug/hold-query";
import { sessionKey } from "~/query";

const bans: Record<string, Pick<UserBan, "automatic" | "verification_required">> = {
	Banned: { automatic: false, verification_required: false },
	"Age check": { automatic: true, verification_required: true }
};

export const SessionDebugPanel: FC = () => {
	const { plan, status, email, ban } = useDialKit("Session", {
		plan: select("Free", "Premium"),
		status: select(...UserStatuses),
		email: select("Confirmed", "Unconfirmed"),
		ban: select(...Object.keys(bans))
	}, panel("session"));

	useEffect(() => {
		if ([plan, status, email, ban].every((value) => value === unchanged)) return;
		return holdQuery<Session>(sessionKey(), (session) => ({
			...session,
			user: {
				...session.user,
				...(plan !== unchanged && { premium: plan === "Premium" }),
				...(status !== unchanged && { status: status as UserStatus }),
				...(email !== unchanged && { email_confirmed_at: email === "Confirmed" ? session.user.created_at : null }),
				...(bans[ban] && { ban: { ...bans[ban], at: new Date().toISOString(), appealed: false } })
			}
		}));
	}, [plan, status, email, ban]);

	return null;
};
