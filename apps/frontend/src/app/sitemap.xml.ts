import { events, news, press } from "~/features";
import { locales } from "~/i18n";
import { absoluteUrl } from "~/urls";

// Public pages worth finding in search. Leave out anything that needs an account.
const pathnames = [
	"",
	"/about",
	"/branding",
	"/download",
	events && "/events",
	"/guidelines",
	"/guides/mental-health",
	news && "/news",
	"/payments",
	press && "/press",
	"/privacy",
	"/sign-up",
	"/terms"
].filter((pathname) => pathname !== false);

const data = `
<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${locales
	.flatMap((locale) => pathnames.map((pathname) => `\t<url><loc>${absoluteUrl(`/${locale}${pathname}`).href}</loc></url>`))
	.join("\n")}
</urlset>
`.trim();

export const loader = () => data;
