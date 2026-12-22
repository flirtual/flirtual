// In milliseconds.
const interval = 20_000;

// Apple's `URLSession` reuses idle HTTP/3 connections the network may have dropped, after as
// little as ~30s on cellular, so the connection to the API is never left idle that long.
export function keepAppleConnectionAlive(origin: string) {
	// iOS, and macOS Safari.
	const { userAgent } = navigator;
	if (!/iPhone|iPad|iPod|Macintosh/.test(userAgent) || /Chrome\/|Firefox\//.test(userAgent)) return;

	const ping = () => {
		if (document.visibilityState !== "visible") return;

		// Credentialed to share the API's connection; no custom headers, so no preflight.
		void fetch(new URL("/v1/health", origin), { credentials: "include", cache: "no-store" }).catch(
			() => {},
		);
	};

	setInterval(ping, interval);
	document.addEventListener("visibilitychange", ping);
}
