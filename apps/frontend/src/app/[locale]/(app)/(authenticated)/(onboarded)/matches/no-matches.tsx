import type { FC } from "react";
import { useTranslation } from "react-i18next";

import { ButtonLink } from "~/components/button";
import { HeartIcon } from "~/components/icons/gradient/heart";
import { PeaceIcon } from "~/components/icons/gradient/peace";
import { homieMode } from "~/features";
import { urls } from "~/urls";

export const NoMatches: FC = () => {
	const { t } = useTranslation();

	return (
		<div className="flex grow flex-col items-center justify-center gap-6 px-8 py-16 text-center">
			<div className="flex items-center gap-3">
				<HeartIcon className="h-13" />
				{homieMode && <PeaceIcon className="-mx-[0.57rem] h-13" />}
			</div>
			<div className="flex max-w-xs flex-col gap-2">
				<h2 className="font-montserrat text-xl font-bold text-balance">{t("no_matches_title")}</h2>
				<p className="text-pretty text-black-60 dark:text-white-40">
					{t(homieMode ? "no_matches_description" : "no_matches_description_without_homie_mode")}
				</p>
			</div>
			<ButtonLink href={urls.discover("dates")} size="sm">
				{t("browse_profiles")}
			</ButtonLink>
		</div>
	);
};
