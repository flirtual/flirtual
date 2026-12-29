import { lazy } from "react";

import { loadWithRetry } from "~/lazy";

export const InputImageSet = lazy(() => loadWithRetry(() => import("./component")));
export type * from "./component";
