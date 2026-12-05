import { updatePreferences } from "@flirtual/api-client";
import type { Preferences } from "@flirtual/api-client";
import type { Session } from "~/api/auth";
import { getPreferences } from "~/preferences";
import { mutate, sessionKey, useMutation } from "~/query";

import { useMediaQuery } from "./use-media-query";
import { usePreferences } from "./use-preferences";
import { getSession } from "./use-session";

export type Theme = "dark" | "light";
export type LocalTheme = "system" | Theme;
export type ThemeStyle = "default" | "friend";

export type PreferenceTheme = Preferences["theme"];
export const themes = ["light", "dark", "system"] as const satisfies ReadonlyArray<PreferenceTheme>;

declare global {
	// eslint-disable-next-line vars-on-top
	var localTheme: LocalTheme | undefined;
	// eslint-disable-next-line vars-on-top
	var theme: Theme;
	// eslint-disable-next-line vars-on-top
	var themeStyle: ThemeStyle;
	// eslint-disable-next-line vars-on-top
	var fontSize: number;
}

export async function getTheme(): Promise<Theme> {
	const localTheme = await getPreferences<PreferenceTheme>("theme") || "system";
	if (localTheme !== "system") return localTheme;

	return globalThis.theme = matchMedia("(prefers-color-scheme: dark)").matches
		? "dark"
		: "light";
}

export function useTheme() {
	const [localTheme, setLocalTheme] = usePreferences<PreferenceTheme>("theme", globalThis.localTheme ?? "system");

	// const session = useOptionalSession();
	// const sessionTheme = session?.user.preferences?.theme;

	const prefersDark = useMediaQuery("(prefers-color-scheme: dark)", false);

	const theme = localTheme === "system"
		? prefersDark
			? "dark"
			: "light"
		: localTheme;

	const { mutateAsync } = useMutation({
		mutationKey: sessionKey(),
		onMutate: async (theme: PreferenceTheme) => {
			await Promise.all([
				setLocalTheme(theme),
				mutate<Session | null>(sessionKey(), (session) =>
					session
						? ({
								...session,
								user: {
									...session.user,
									preferences: {
										...session.user.preferences,
										theme
									}
								}
							})
						: null)
			]);
		},
		mutationFn: async (theme) => {
			const session = await getSession();
			if (!session) return;

			await updatePreferences({ path: { user_id: session.user.id }, body: { theme }, throwOnError: true });
		},
	});

	return [
		theme,
		mutateAsync,
		{
			prefersDark,
			// sessionTheme,
			localTheme
		}
	] as const;
}
