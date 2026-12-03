import type { FC } from "react";
import { Trans } from "react-i18next";

import ImageWrapped from "@flirtual/assets/news/wrapped.png?as=metadata";

import { commonComponents, ExpandableImage } from "./common";

export const Wrapped2024: FC<{ onSaved?: () => void }> = () => (
	<Trans
		components={{
			...commonComponents,
			"image-wrapped": (
				<ExpandableImage className="w-full rounded-lg" src={ImageWrapped} />
			)
		}}
		i18nKey="news.2024_wrapped.body"
	/>
);
