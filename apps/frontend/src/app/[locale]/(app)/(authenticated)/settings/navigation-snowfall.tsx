import { Snowflake } from "lucide-react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";

import { InputSwitch } from "~/components/inputs";
import { useSnowfall } from "~/components/snowfall";

export const NavigationSnowfall: FC = () => {
	const { t } = useTranslation();
	const { on, autoOn, snowfall, setSnowfall } = useSnowfall();

	if (!on && !autoOn) return null;

	const value = snowfall !== "never";

	return (
		<div className="flex items-center justify-between gap-4 px-6 text-black-80 dark:text-white-20 vision:text-white-20">
			<span className="flex items-center gap-2 font-montserrat font-semibold">
				<Snowflake className="w-6" />
				{t("snowfall")}
			</span>
			<InputSwitch
				no={t("off")}
				value={value}
				yes={t("on")}
				onChange={(next) => {
					if (next === value) return;
					setSnowfall(next ? "auto" : "never");
				}}
			/>
		</div>
	);
};
