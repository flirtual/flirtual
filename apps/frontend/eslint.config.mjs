import { configure } from "@ariesclark/eslint-config";
import reactHooks from "eslint-plugin-react-hooks";

export default configure({
	next: false,
	tailwind: true,
	settings: {
		react: {
			version: 19
		},
		tailwindcss: {
			cssConfigPath: "src/app/index.css"
		}
	},
	ignores: [
		"paraglide/",
		"src/paraglide/",
		"src/generated/",
		"messages/",
		"i18n/.staging/",
		"android/",
		"ios/",
		"visionos/",
		"**/*.md",
	],
	rules: {
		// The React Compiler's own checks, so lint catches what it would otherwise skip at build time.
		...reactHooks.configs["recommended-latest"].rules,

		// todo: disable eventually, flags bug-prone code.
		"react-hooks-extra/no-direct-set-state-in-use-effect": "off",

		"react-refresh/only-export-components": [
			"warn",
			{
				allowConstantExport: true,
				// Preserved from the base config, which this rule would otherwise replace.
				allowExportNames: ["meta", "links", "headers", "loader", "action", "clientLoader", "clientAction", "handle", "shouldRevalidate", "clientMiddleware"]
			}
		],

		"perfectionist/sort-imports": [
			"error",
			{
				// Preserved from the base config, which this rule would otherwise replace.
				newlinesBetween: "always",
				groups: [
					"builtin",
					"external",
					["internal", "internal-type"],
					["parent", "parent-type", "sibling", "sibling-type", "index", "index-type"],
					"side-effect",
					"object",
					"unknown"
				],
				// Workspace packages are ours, so they sort with "~/" rather than with dependencies.
				internalPattern: ["^~/.+", "^@flirtual/.+"]
			}
		],

		"node/prefer-global/buffer": "off",
		"node/prefer-global/process": "off",
		// "antfu/no-top-level-await": "off",
		"no-restricted-syntax": [
			"error",
			// Preserved from the base config, which this rule would otherwise replace.
			"TSEnumDeclaration[const=true]",
			"TSExportAssignment",
			{
				selector: "ImportDeclaration[source.value='ms']:not(:has(ImportAttribute[key.name='type'][value.value='macro']))",
				message: "Import \"ms\" with { type: \"macro\" } so values are inlined at build time."
			}
		],
		"no-restricted-imports": [
			"error",
			{
				paths: [
					{
						name: "react-router",
						importNames: ["Navigate", "useNavigate", "useMatch", "redirect"],
						message: "Import from \"~/i18n\" instead."
					},
					{
						name: "posthog-js",
						message: "Import from \"~/analytics-posthog\" instead."
					},
					{
						name: "react-dom/server",
						message: "Render into a DOM node instead."
					}
				]
			}
		]
	}
});
