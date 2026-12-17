import montserratNormal from "@fontsource-variable/montserrat/files/montserrat-latin-wght-normal.woff2?url";
import nunitoNormal from "@fontsource-variable/nunito/files/nunito-latin-wght-normal.woff2?url";
import { LazyMotion } from "motion/react";
import type { FC, PropsWithChildren } from "react";
import { memo, useEffect } from "react";
import { preconnect, preload } from "react-dom";
import { useSSR as useTranslateSSR, useTranslation } from "react-i18next";
import {
	href,
	Links,
	Meta,
	Scripts,
	ScrollRestoration,
	useParams
} from "react-router";

import OpenGraphImage from "@flirtual/assets/icon-background.svg?w=1000&h=1000&format=png&no-inline&imagetools";
import TwitterImage from "@flirtual/assets/icon-background.svg?w=1000&h=1000&no-inline&imagetools";
import AppleIcon from "@flirtual/assets/icon-background.svg?w=180&h=180&format=png&no-inline&imagetools";
import Icon from "@flirtual/assets/icon-color.svg?no-inline";
import Icon16x16 from "@flirtual/assets/icon-color.svg?w=16&h=16&fit=contain&background=transparent&format=png&no-inline&imagetools";
import Icon32x32 from "@flirtual/assets/icon-color.svg?w=32&h=32&fit=contain&background=transparent&format=png&no-inline&imagetools";
import Icon48x48 from "@flirtual/assets/icon-color.svg?w=48&h=48&fit=contain&background=transparent&format=png&no-inline&imagetools";
import IconDark from "@flirtual/assets/icon-dark.svg?no-inline";

import type { Route } from "./+types/root";
import { App } from "./app";
import * as brand from "./brand";
import { isAppOutdated } from "./capacitor";
import { HavingIssuesViewport } from "./components/error";
import { Loading } from "./components/loading";
import { ConditionalSnowfall } from "./components/snowfall";
import { UpdateRequiredDialog } from "./components/update-required";
import {
	apiOrigin,
	appBundleId,
	appStoreId,
	client,
	development,
	nativeOverride,
	platformOverride,
	preview,
	siteOrigin
} from "./const";
import { homieMode, vrTags } from "./features";
import { useDeepLinks } from "./hooks/use-deep-links";
import { device } from "./hooks/use-device";
import { useKeyboardViewport } from "./hooks/use-keyboard-viewport";
import { logOnce } from "./hooks/use-log";
import { usePreferences } from "./hooks/use-preferences";
import { useSystemBarsTheme } from "./hooks/use-system-bars";
import { useTheme } from "./hooks/use-theme";
import type { LocalTheme } from "./hooks/use-theme";
import {
	defaultLocale,
	i18n,
	localePathnameRegex,
	locales,
	redirect,
	replaceLanguage,
	useMatch
} from "./i18n";
import type { Locale } from "./i18n";
import { isLocale } from "./i18n/languages";
import { RedirectBoundary } from "./redirect";
import { absoluteUrl, bucketOrigins, urls } from "./urls";

import "@fontsource-variable/montserrat";
import "@fontsource-variable/nunito";
import "./api-client";
import "./app/index.css";

export const clientMiddleware: Array<Route.ClientMiddlewareFunction> = [
	({ params: { locale }, request }) => {
		if (!locale || isLocale(locale)) return;

		const { pathname, search } = new URL(request.url);
		throw redirect(`${pathname}${search}`);
	}
];

export function meta({
	location: { pathname },
	params: { locale }
}: Pick<Route.MetaArgs, "location" | "params">): Route.MetaDescriptors {
	const document: Route.MetaDescriptors = [
		{ charSet: "utf-8" },
		{ name: "viewport", content: "width=device-width, initial-scale=1, maximum-scale=1, viewport-fit=cover, user-scalable=no" }
	];

	if (!locale || !isLocale(locale)) return document;
	const t = i18n.getFixedT(locale);
	const socialDescription = vrTags ? t("meta_social_description") : t("meta_social_description_without_vr");

	return [
		...document,

		{ title: brand.name },
		{ name: "description", content: vrTags ? t("meta_description") : t("meta_description_without_vr") },

		{ name: "theme-color", media: "(prefers-color-scheme: light)", content: "#ffffff" },
		{ name: "theme-color", media: "(prefers-color-scheme: dark)", content: "#111111" },

		{ name: "twitter:card", content: "summary" },
		urls.socials.x && { name: "twitter:site", content: `@${urls.socials.x.split("x.com/")[1]}` },
		{ name: "twitter:title", content: brand.name },
		{ name: "twitter:description", content: socialDescription },
		{ name: "twitter:image:type", content: "image/webp" },
		{ name: "twitter:image:width", content: 1000 },
		{ name: "twitter:image:height", content: 1000 },
		{ name: "twitter:image", content: TwitterImage },
		{ property: "og:title", content: brand.name },
		{ property: "og:description", content: socialDescription },
		{ property: "og:image:type", content: "image/png" },
		{ property: "og:image:width", content: 1000 },
		{ property: "og:image:height", content: 1000 },
		{ property: "og:image", content: OpenGraphImage },
		{ property: "og:type", content: "website" },

		{ name: "application-name", content: brand.name },
		{ name: "category", content: "technology" },

		{ name: "mobile-web-app-capable", content: "yes" },

		appStoreId && { name: "apple-itunes-app", content: `app-id=${appStoreId}` },
		{ name: "apple-mobile-web-app-title", content: brand.name },
		{ name: "apple-mobile-web-app-status-bar-style", content: "default" },
		appStoreId && { property: "al:ios:app_store_id", content: appStoreId },
		urls.apps.apple && { property: "al:ios:url", content: urls.apps.apple },
		{ property: "al:android:package", content: appBundleId },
		{ property: "al:android:url", content: urls.apps.google },
		{ property: "al:web:should_fallback", content: (true).toString() },
		{ property: "al:web:url", content: siteOrigin },

		{ name: "darkreader-lock" },

		{ tagName: "link", rel: "manifest", href: href("/manifest.json") },

		{ tagName: "link", rel: "icon", type: "image/png", sizes: "48x48", href: Icon48x48 },
		{ tagName: "link", rel: "icon", type: "image/svg+xml", sizes: "any", href: Icon },
		{ tagName: "link", rel: "icon", type: "image/png", sizes: "32x32", href: Icon32x32 },
		{ tagName: "link", rel: "icon", type: "image/png", sizes: "16x16", href: Icon16x16 },
		{ tagName: "link", rel: "apple-touch-icon", type: "image/png", sizes: "180x180", href: AppleIcon },
		{ tagName: "link", rel: "mask-icon", color: brand.accentColor, href: IconDark },

		(development || preview) && {
			tagName: "meta",
			name: "robots",
			content: "noindex, nofollow"
		},

		{
			tagName: "link",
			key: "canonical",
			rel: "canonical",
			hrefLang: locale,
			href: absoluteUrl(replaceLanguage(pathname, locale as Locale, pathname)).href
		},
		{
			tagName: "link",
			key: "alternate-default",
			rel: "alternate",
			hrefLang: "x-default",
			href: absoluteUrl(replaceLanguage(pathname, null, pathname)).href
		},
		...locales.map((locale) => {
			const { href } = absoluteUrl(replaceLanguage(pathname, locale, pathname));

			return ({
				tagName: "link",
				key: `alternate-${locale}`,
				rel: "alternate",
				hrefLang: locale,
				href
			});
		})
	].filter(Boolean);
}

const loadMotionFeatures = async () => (await import("./motion")).default;

const BeforeRenderScript: FC = memo(() => {
	const beforeRender = (localePathnameRegex: RegExp, friendsPathname: string | null) => {
		const localTheme = globalThis.localTheme = JSON.parse(localStorage.getItem(".theme") || `"system"`) as LocalTheme;
		const prefersDark = matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";

		const theme = globalThis.theme = localTheme === "system" ? prefersDark : localTheme;
		const themeStyle = globalThis.themeStyle = friendsPathname !== null && location.pathname.replace(localePathnameRegex, "/") === friendsPathname ? "friend" : "default";

		Object.assign(document.body.dataset, { theme, themeStyle });

		const fontSize = globalThis.fontSize = Number.parseFloat(JSON.parse(localStorage.getItem(".font_size") || "16") as string) || 16;
		document.documentElement.style.setProperty("font-size", `${fontSize}px`);
	};

	return (
		<script
			// eslint-disable-next-line react-dom/no-dangerously-set-innerhtml
			dangerouslySetInnerHTML={{
				__html: `(${beforeRender})(${[
					localePathnameRegex,
					JSON.stringify(homieMode ? urls.discover("homies") : null)
				].join(", ")})`
			}}
		/>
	);
});

export function Layout({ children }: PropsWithChildren) {
	const { locale: _locale } = useParams();
	const locale = _locale && isLocale(_locale) ? _locale : defaultLocale;

	useTranslateSSR(i18n.store.data, locale);
	useEffect(() => void i18n.changeLanguage(locale), [locale]);
	useDeepLinks();

	// WebKit only shows swipe snapshots with automatic scroll restoration. <ScrollRestoration />
	// sets it to manual, but still works without it.
	useEffect(() => {
		if (device.nativeNavigation) history.scrollRestoration = "auto";
	}, []);

	preconnect(apiOrigin);
	bucketOrigins.map((origin) => preconnect(origin));
	preload(montserratNormal, { as: "font", type: "font/woff2", crossOrigin: "anonymous" });
	preload(nunitoNormal, { as: "font", type: "font/woff2", crossOrigin: "anonymous" });

	const [theme] = useTheme();

	useSystemBarsTheme(theme === "dark");

	const homiesMatch = useMatch(urls.discover("homies"));
	const themeStyle = homieMode && homiesMatch ? "friend" : "default";

	const [fontSize] = usePreferences<number>("font_size", 16);

	useKeyboardViewport();

	const { t } = useTranslation();

	if (client)
		logOnce(
			`\n%c${t("console_message")}`,
			`padding: 0 0.5rem; background-image: linear-gradient(to right, ${brand.dateColors[0]}, ${brand.dateColors[1]}); white-space: pre; display: block; text-align: center; font-weight: bold; border-radius: .5rem`,
			`\n${[
				[t("translate"), urls.resources.translate(i18n.language as Locale)],
				[t("source_code"), urls.resources.developers]
			].filter(([, url]) => url).map(([label, url]) => `${label} → ${url}\n`).join("")}\n`
		);

	return (
		<html
			suppressHydrationWarning
			style={{
				"--safe-area-inset-top": "env(safe-area-inset-top, 0px)",
				"--safe-area-inset-left": "env(safe-area-inset-left, 0px)",
				"--safe-area-inset-right": "env(safe-area-inset-right, 0px)",
				"--safe-area-inset-bottom": "var(--keyboard-safe-area-inset-bottom, env(safe-area-inset-bottom, 0px))",
				fontSize: `${fontSize || 16}px`
			} as React.CSSProperties}
			lang={locale}
		>
			<head>
				<Meta />
				<Links />
			</head>
			<body
				suppressHydrationWarning
				ref={(element) => {
					if (!element) return;

					const native = nativeOverride || device.native;
					if (native) element.dataset.native = "";

					element.dataset.platform = platformOverride || device.platform;
				}}
				className="flex min-h-screen flex-col bg-white-20 font-nunito text-black-80 antialiased data-vision:bg-transparent data-[theme=dark]:bg-black-70 data-[theme=dark]:text-white-20 desktop:bg-cream desktop:data-[theme=dark]:bg-black-80"
				data-theme={theme}
				data-theme-style={themeStyle}
			>
				<BeforeRenderScript />
				<ConditionalSnowfall />
				<RedirectBoundary>
					<LazyMotion
						strict
						features={loadMotionFeatures}
					>
						{children}
					</LazyMotion>
				</RedirectBoundary>
				<ScrollRestoration />
				<Scripts />
			</body>
		</html>
	);
}

export default App;

export function ErrorBoundary({ error }: Route.ErrorBoundaryProps) {
	if (isAppOutdated(error)) return <UpdateRequiredDialog />;

	return <HavingIssuesViewport error={error} />;
}

export { Loading as HydrateFallback };
