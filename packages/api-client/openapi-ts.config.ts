import { defineConfig } from "@hey-api/openapi-ts";

// The API's OpenAPI document, written by `mix ash_rest.open_api` in apps/api. Each app configures
// the client it imports with `client.setConfig()`.
export default defineConfig({
	input: "../../apps/api/priv/open_api.json",
	output: "src/generated",
	plugins: [
		{
			name: "@hey-api/client-fetch",
			throwOnError: true,
		},
		"@tanstack/react-query",
	],
});
