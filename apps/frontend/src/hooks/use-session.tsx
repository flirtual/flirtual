import { PushNotifications } from "@capacitor/push-notifications";
import ms from "ms" with { type: "macro" };
import { useEffect } from "react";
import { useSearchParams } from "react-router";

import { impersonateUser, signOut, stopImpersonating } from "@flirtual/api-client";
import type { Session, UserBan } from "~/api/user";
import type {
	MinimalQueryOptions
} from "~/query";
import {
	evictQueries,
	invalidate,
	mutate,
	queryClient,
	sessionFetcher,
	sessionKey,
	useQuery
} from "~/query";
import { throwRedirect } from "~/redirect";
import { absoluteUrl, allowedOrigins, isInternalHref, toRelativeUrl, urls } from "~/urls";

import { device } from "./use-device";

export async function logout() {
	await mutate(sessionKey(), null);

	const { native } = device;

	await Promise.all([
		native && PushNotifications.unregister(),
		signOut().catch(() => null)
	]);

	await evictQueries();
	await invalidate();

	window.location.reload();
}

export async function impersonate(userId: string) {
	await impersonateUser({ body: { user_id: userId } });
	window.location.reload();
}

export async function revokeImpersonate() {
	await stopImpersonating();
	window.location.reload();
}

export const getSession = () => queryClient.ensureQueryData<Session | null>({ queryKey: sessionKey() });

export function useOptionalSession(queryOptions: MinimalQueryOptions<Session | null> = {}): Session | null {
	// postpone(useOptionalSession.name);

	const session = useQuery({
		placeholderData: null,
		...queryOptions,
		queryKey: sessionKey(),
		queryFn: sessionFetcher,
	});

	const loggedIn = !!session;
	useEffect(() => {
		if (!loggedIn) return void cookieStore.delete("logged_in");
		void cookieStore.set({ name: "logged_in", value: "", expires: Date.now() + ms("1y") });
	}, [loggedIn]);

	return session ?? null;
}

export function verifyAgeDirect(ban: UserBan) {
	return !!ban.automatic && !!ban.verification_required;
}

export function useGuest() {
	const session = useOptionalSession();
	const [searchParameters] = useSearchParams();

	let next = searchParameters.get("next");
	if (next && !allowedOrigins.includes(absoluteUrl(next).origin)) next = null;

	if (session?.user.ban)
		next = verifyAgeDirect(session.user.ban) ? urls.verifyAge : urls.banned;

	if (!next)
		next = session?.user.status === "registered"
			? urls.onboarding(1)
			: urls.discover("dates");

	if (session && !searchParameters.has("token")) {
		if (isInternalHref(next)) throwRedirect(next);
		location.assign(next);
	}
}

export function useSession(queryOptions: MinimalQueryOptions<Session | null> = {}) {
	const session = useQuery({
		...queryOptions,
		queryKey: sessionKey(),
		queryFn: sessionFetcher
	});

	if (!session) throwRedirect(urls.login(toRelativeUrl(location)));

	if (session.user.ban)
		throwRedirect(verifyAgeDirect(session.user.ban) ? urls.verifyAge : urls.banned);

	return session;
}
