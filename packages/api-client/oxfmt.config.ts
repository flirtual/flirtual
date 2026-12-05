import { defineConfig } from "oxfmt";

import base from "@flirtual/config/oxfmt";

export default defineConfig({ ...base, ignorePatterns: ["src/generated/**"] });
