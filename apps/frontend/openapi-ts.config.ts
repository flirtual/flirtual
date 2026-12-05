import { defineConfig } from "@hey-api/openapi-ts";

// The API's OpenAPI document, written by `mix ash_rest.open_api` in apps/api.
export default defineConfig({
	input: "../api/priv/open_api.json",
	output: "src/generated/api",
	plugins: [
		{
			name: "@hey-api/client-fetch",
			runtimeConfigPath: "./src/api-client.ts",
			throwOnError: true
		},
		"@tanstack/react-query"
	]
});
