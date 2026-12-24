import { Suspense } from "react";
import type { FC, PropsWithChildren } from "react";

import { development, preview } from "~/const";
import { useHydrated } from "~/hooks/use-hydrated";
import { useOptionalSession } from "~/hooks/use-session";
import { useTranslationPreview } from "~/i18n";

const TaggedDebugger: FC<PropsWithChildren> = ({ children }) => {
	const session = useOptionalSession();
	return session?.user.tags?.includes("debugger") && children;
};

// Everyone in development and on previews. In production, debuggers, and anyone previewing a
// translation, who has no other way to turn it off.
export const DebugAccess: FC<PropsWithChildren> = ({ children }) => {
	const hydrated = useHydrated();
	const translation = useTranslationPreview();
	if (!hydrated) return null;

	return (
		<Suspense fallback={null}>
			{development || preview || translation ? children : <TaggedDebugger>{children}</TaggedDebugger>}
		</Suspense>
	);
};
