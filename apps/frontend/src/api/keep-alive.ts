import ms from "ms" with { type: "macro" };
import type { ConfiguredMiddleware } from "wretch";

import { urls } from "~/urls";

// Apple's `URLSession` reuses idle HTTP/3 connections the network may have dropped, after as
// little as ~30s on cellular.
const idleLimit = ms("20s");

let lastRequestAt = Date.now();

export const noteApiRequest: ConfiguredMiddleware = (next) => (url, options) => {
	lastRequestAt = Date.now();
	return next(url, options);
};

function ping() {
	if (document.visibilityState !== "visible" || Date.now() - lastRequestAt < idleLimit) return;
	lastRequestAt = Date.now();

	// Credentialed to share the API's connection; no custom headers, so no preflight.
	void fetch(new URL("health", urls.api), { credentials: "include", cache: "no-store" })
		.catch(() => {});
}

export function keepApiConnectionAlive() {
	// iOS, and macOS Safari.
	const { userAgent } = navigator;
	if (!/iPhone|iPad|iPod|Macintosh/.test(userAgent) || /Chrome\/|Firefox\//.test(userAgent)) return;

	setInterval(ping, ms("5s"));
	document.addEventListener("visibilitychange", ping);
}
