import { Suspense } from "react";
import type { FC, PropsWithChildren } from "react";

import { development, preview } from "~/const";
import { useHydrated } from "~/hooks/use-hydrated";
import { useOptionalSession } from "~/hooks/use-session";

const TaggedDebugger: FC<PropsWithChildren> = ({ children }) => {
	const session = useOptionalSession();
	return session?.user.tags?.includes("debugger") && children;
};

// Everyone in development and on previews, and debuggers in production.
export const DebugAccess: FC<PropsWithChildren> = ({ children }) => {
	const hydrated = useHydrated();
	if (!hydrated) return null;

	return (
		<Suspense fallback={null}>
			{development || preview ? children : <TaggedDebugger>{children}</TaggedDebugger>}
		</Suspense>
	);
};
