import { useEffect } from "react";
import invariant from "tiny-invariant";

import { vrTags } from "~/features";
import { i18n } from "~/i18n";
import { isLocale } from "~/i18n/languages";
import { metaMerge, rootMeta } from "~/meta";
import { hideNativeNavigation } from "~/native-navigation";

import type { Route } from "./+types/page";
import { TileGuide, TileProvider } from "./tiles";
import { Hero } from "./tiles/0";
import { AvatarProfiles } from "./tiles/1";
import { Carousel } from "./tiles/2";
import { Testimonial } from "./tiles/3";
import { TheEnd } from "./tiles/4";

export const meta: Route.MetaFunction = (options) => {
	invariant(isLocale(options.params.locale));
	const t = i18n.getFixedT(options.params.locale);

	return metaMerge([
		...rootMeta(options),
		...(vrTags
			? [
					{ title: t("page_title", { name: t("landing_meta_title") }) },
					{ name: "description", content: t("landing_meta_description") }
				]
			: [])
	]);
};

const tiles = [
	Hero,
	AvatarProfiles,
	Carousel,
	Testimonial,
	TheEnd
];

export default function LandingPage() {
	// The tiles pad themselves clear of the sides, so their backgrounds can run beneath them.
	useEffect(() => {
		hideNativeNavigation({ edgeToEdge: true });
		return () => hideNativeNavigation();
	}, []);

	return (
		<TileProvider>
			<div className="flex h-screen snap-x snap-mandatory overflow-y-hidden scroll-smooth bg-black-80 text-white-20 desktop:snap-y desktop:flex-col desktop:overflow-x-hidden desktop:overflow-y-scroll">
				{/* eslint-disable-next-line react/no-array-index-key */}
				{tiles.map((Tile, index) => <Tile id={index} key={index} />)}
				<TileGuide tileCount={tiles.length} />
			</div>
		</TileProvider>
	);
}
