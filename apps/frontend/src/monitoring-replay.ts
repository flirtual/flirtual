import { replayIntegration } from "@sentry/react-router";

export const replay = replayIntegration({
	maskAllText: false,
	blockAllMedia: false,
	maskFn: (text) => text.replaceAll(/\S/g, "█"),
	mask: ["[data-sensitive]"],
	block: ["div[data-sensitive]", "img[data-sensitive]", "[data-sensitive] img"],
	ignore: ["[data-ignore]"],
	maskAttributes: [
		"title",
		"aria-label",
		"alt",
		"href"
	]
});
