import { lazy } from "react";
import type { FC } from "react";

import { DebugAccess } from "./debug-access";

const DebugPanels = lazy(() => import("./panels").then(({ DebugPanels }) => ({ default: DebugPanels })));

export const DebugTools: FC = () => <DebugAccess><DebugPanels /></DebugAccess>;
