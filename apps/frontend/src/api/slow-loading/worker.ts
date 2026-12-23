declare const self: ServiceWorkerGlobalScope;

const apiOrigin = new URL(import.meta.env.VITE_API_URL as string).origin;

self.addEventListener("install", () => void self.skipWaiting());
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));
self.addEventListener("fetch", (event) => {
	const { destination, method, url } = event.request;
	if (method !== "GET") return;

	const { origin } = new URL(url);
	const photo = destination === "image" && origin !== self.location.origin;
	if (!photo && origin !== apiOrigin) return;

	event.respondWith((async () => {
		await new Promise((resolve) => setTimeout(resolve, photo ? 3000 : 1500));
		return fetch(event.request);
	})());
});

export {};
