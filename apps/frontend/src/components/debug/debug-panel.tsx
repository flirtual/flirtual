import { lazy } from "react";
import type { FC } from "react";

import { DebugAccess } from "./debug-access";

export function debugPanel(load: () => Promise<{ default: FC }>): FC {
	const Panel = lazy(load);
	return () => <DebugAccess><Panel /></DebugAccess>;
}
