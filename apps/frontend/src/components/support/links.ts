import { supportOrigin } from "~/brand";
import { siteOrigin } from "~/const";
import { deepLinkToRelativeUrl } from "~/urls";

export type ArticleLink
	= | { type: "article"; id: number }
		| { type: "contact" }
		| { type: "external" }
		| { type: "internal"; href: string };

function portal(url: URL) {
	return url.hostname.endsWith(".freshdesk.com")
		|| (!!supportOrigin && url.origin === new URL(supportOrigin).origin);
}

export function resolveArticleLink(href: string): ArticleLink {
	let url: URL;

	try {
		url = new URL(href, supportOrigin ?? siteOrigin);
	}
	catch {
		return { type: "external" };
	}

	if (portal(url)) {
		if (/\/support\/tickets\/new\/?$/.test(url.pathname)) return { type: "contact" };

		const id = /\/support\/solutions\/articles\/(\d+)/.exec(url.pathname)?.[1];
		return id ? { type: "article", id: Number(id) } : { type: "external" };
	}

	const relative = deepLinkToRelativeUrl(url.href);
	return relative ? { type: "internal", href: relative } : { type: "external" };
}
