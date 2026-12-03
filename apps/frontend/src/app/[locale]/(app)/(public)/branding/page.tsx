import { Trans, useTranslation } from "react-i18next";
import invariant from "tiny-invariant";

import IconBackgroundSVG from "@flirtual/assets/icon-background.svg";
import IconBackgroundPNG from "@flirtual/assets/icon-background.svg?w=1000&format=png&quality=100&imagetools";
import IconColorSVG from "@flirtual/assets/icon-color.svg";
import IconColorPNG from "@flirtual/assets/icon-color.svg?w=1000&format=png&quality=100&imagetools";
import IconDarkSVG from "@flirtual/assets/icon-dark.svg";
import IconDarkPNG from "@flirtual/assets/icon-dark.svg?w=1000&format=png&quality=100&imagetools";
import IconLightSVG from "@flirtual/assets/icon-light.svg";
import IconLightPNG from "@flirtual/assets/icon-light.svg?w=1000&format=png&quality=100&imagetools";
import LogoBackgroundSVG from "@flirtual/assets/logo-background.svg";
import LogoBackgroundPNG from "@flirtual/assets/logo-background.svg?w=3468&format=png&quality=100&imagetools";
import LogoDarkSVG from "@flirtual/assets/logo-dark.svg";
import LogoDarkPNG from "@flirtual/assets/logo-dark.svg?w=3468&format=png&quality=100&imagetools";
import LogoLightSVG from "@flirtual/assets/logo-light.svg";
import LogoLightPNG from "@flirtual/assets/logo-light.svg?w=3468&format=png&quality=100&imagetools";
import * as brand from "~/brand";
import { ButtonLink } from "~/components/button";
import { InlineLink } from "~/components/inline-link";
import { ModelCard } from "~/components/model-card";
import { homieMode } from "~/features";
import { i18n } from "~/i18n";
import { isLocale } from "~/i18n/languages";
import { metaMerge, rootMeta } from "~/meta";
import { urls } from "~/urls";

import type { Route } from "./+types/page";
import { ColorBlock } from "./color-block";
import { ImageList } from "./image-list";

export const meta: Route.MetaFunction = (options) => {
	invariant(isLocale(options.params.locale));
	const t = i18n.getFixedT(options.params.locale);

	return metaMerge([
		...rootMeta(options),
		{ title: t("page_title", { name: t("branding") }) }
	]);
};

const sameColor = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();

const isSolid = ([from, to]: brand.ColorPair) => sameColor(from, to);

function gradient(pair: brand.ColorPair) {
	return isSolid(pair) ? pair[0] : `linear-gradient(to right, ${pair[0]}, ${pair[1]})`;
}

const solidDateColors = isSolid(brand.dateColors);
const distinctDarkColors = !brand.dateColors.every((color, index) => sameColor(color, brand.dateDarkColors[index]!));

export default function BrandingPage() {
	const { t } = useTranslation();

	return (
		<ModelCard
			className="w-full desktop:max-w-xl"
			containerProps={{ className: "gap-8" }}
			title={t("branding")}
		>
			<p>
				<Trans
					components={{
						contact: <InlineLink href={urls.resources.pressEmail} />
					}}
					i18nKey="branding_intro"
				/>
			</p>
			<div className="flex flex-col gap-4">
				<span className="text-2xl font-semibold">
					{t("our_logo")}
				</span>
				<span>{t("branding_logo_rules")}</span>
				<ImageList
					items={[
						{
							name: "logo-background",
							sources: {
								png: LogoBackgroundPNG,
								svg: LogoBackgroundSVG,
							}
						},
						{
							name: "logo-light",
							dark: true,
							sources: {
								png: LogoLightPNG,
								svg: LogoLightSVG,
							}
						},
						{
							name: "logo-dark",
							sources: {
								png: LogoDarkPNG,
								svg: LogoDarkSVG,
							}
						},
					]}
				/>
			</div>
			<div className="flex flex-col gap-4">
				<span className="text-2xl font-semibold">
					{t("mark_only")}
				</span>
				<span>{t("branding_icon_usage")}</span>
				<ImageList
					items={[
						{
							name: "icon-background",
							sources: {
								png: IconBackgroundPNG,
								svg: IconBackgroundSVG,
							}
						},
						{
							name: "icon-color",
							sources: {
								png: IconColorPNG,
								svg: IconColorSVG,
							}
						},
						{
							name: "icon-light",
							dark: true,
							sources: {
								png: IconLightPNG,
								svg: IconLightSVG,
							}
						},
						{
							name: "icon-dark",
							sources: {
								png: IconDarkPNG,
								svg: IconDarkSVG,
							}
						}
					]}
					className="desktop:grid-cols-4"
				/>
			</div>
			<div className="flex flex-col gap-4">
				<span className="text-2xl font-semibold">
					{t("colors")}
				</span>
				<div className="flex flex-wrap gap-2 text-white-20">
					{solidDateColors
						? <ColorBlock name={t("accent")} value={brand.accentColor} />
						: (
								<ColorBlock
									name={t("gradient")}
									value={gradient(brand.dateColors)}
								/>
							)}
					{distinctDarkColors && (
						<ColorBlock
							name={t("dark_mode")}
							value={gradient(brand.dateDarkColors)}
						/>
					)}
					{homieMode && (
						<ColorBlock
							name={t("homie_mode")}
							value={gradient(brand.homieColors)}
						/>
					)}
					{!solidDateColors && <ColorBlock name={t("accent")} value={brand.accentColor} />}
					<ColorBlock
						name={t("background")}
						invert
						value={brand.backgroundColor}
					/>
				</div>
			</div>
			<div className="flex flex-col gap-4">
				<span className="text-2xl font-semibold">
					{t("branding_need_more")}
				</span>
				<span>{t("branding_press_kit")}</span>
				<ButtonLink
					download
					className="w-fit"
					href={urls.media("presskit.zip", "static")}
					size="sm"
				>
					{t("download")}
				</ButtonLink>
			</div>
		</ModelCard>
	);
}
