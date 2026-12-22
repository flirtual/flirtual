import { Snowflake } from "lucide-react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";

import { InputSwitch } from "~/components/inputs";
import { snowfallSeason, useSnowfall } from "~/components/snowfall";

export const NavigationSnowfall: FC = () => {
	const { t } = useTranslation();
	const { on, autoOn, snowfall, setSnowfall } = useSnowfall();

	if (!on && !autoOn) return null;

	const value = snowfall !== "never";
	const { month, day } = snowfallSeason.end;

	return (
		<div className="flex items-center justify-between gap-4 px-6 text-black-80 dark:text-white-20 vision:text-white-20">
			<div className="flex items-center gap-2">
				<Snowflake className="w-6 shrink-0" />
				<div className="flex flex-col">
					<span className="font-montserrat font-semibold">{t("snowfall")}</span>
					{autoOn && snowfall !== "always" && (
						<span className="text-sm text-black-50 dark:text-white-50 vision:text-white-50">
							{t("until_date", { date: new Date(2000, month, day) })}
						</span>
					)}
				</div>
			</div>
			<InputSwitch
				value={value}
				onChange={(next) => {
					if (next === value) return;
					setSnowfall(next ? "auto" : "never");
				}}
			/>
		</div>
	);
};
