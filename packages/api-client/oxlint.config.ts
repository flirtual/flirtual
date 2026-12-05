import { defineConfig } from "oxlint";

import base from "@flirtual/config/oxlint";

export default defineConfig({ ...base, ignorePatterns: ["src/generated/**"] });
