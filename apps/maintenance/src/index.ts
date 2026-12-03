import { env } from "cloudflare:workers"

const hourInSeconds = 60 * 60;

export default {
  async fetch(request: Request) {
		const cookie = request.headers.get("cookie");
		if (cookie && cookie.includes(`flirtual-maintenance=${env.TOKEN}`))
			return fetch(request);

		const response = await env.ASSETS.fetch(request);
		const html = response.headers.get("content-type")?.startsWith("text/html");

		const headers = new Headers(response.headers);
		headers.set("retry-after", String(hourInSeconds));
		if (!html) return new Response(response.body, { status: response.status, headers });

		const privacyEmail = env.PRIVACY_EMAIL || `privacy@${new URL(request.url).hostname}`;
		const body = (await response.text()).replaceAll("{privacy_email}", privacyEmail);
		headers.delete("content-length");
		headers.delete("etag");

		return new Response(body, { status: 503, headers });
  }
}
