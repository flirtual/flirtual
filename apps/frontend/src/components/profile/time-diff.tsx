import type { LucideProps } from "lucide-react";
import { Clock1, Clock2, Clock3, Clock4, Clock5, Clock6, Clock7, Clock8, Clock9, Clock10, Clock11, Clock12 } from "lucide-react";
import { useTranslation } from "react-i18next";

import { SensitiveText } from "~/components/sensitive-text";
import { wallClockInTimezone } from "~/date";
import { useSession } from "~/hooks/use-session";
import { useLocale } from "~/i18n";
import { intlLocale } from "~/i18n/languages";

import { Tooltip, TooltipContent, TooltipTrigger } from "../tooltip";

export interface TimeDiffProps {
	diff: number;
	displayName: string;
}

const clockIcons: Array<React.FC<LucideProps> | null> = [
	null,
	Clock1,
	Clock2,
	Clock3,
	Clock4,
	Clock5,
	Clock6,
	Clock7,
	Clock8,
	Clock9,
	Clock10,
	Clock11,
	Clock12,
];

export const TimeDiff: React.FC<TimeDiffProps> = ({ diff, displayName }) => {
	const { t } = useTranslation();
	const [locale] = useLocale();
	const { user: { profile: { timezone } } } = useSession();

	const absDiff = Math.abs(diff);
	const hours = Math.floor(absDiff / 3600);
	const minutes = Math.floor((absDiff % 3600) / 60);
	const formattedDiff = minutes > 0
		? t("time_diff_hm", { sign: diff < 0 ? "-" : "+", hours, minutes })
		: t("time_diff_h", { sign: diff < 0 ? "-" : "+", hours });

	const theirTime = new Date(wallClockInTimezone(new Date(), timezone).getTime() + diff * 1000);
	const formattedTime = theirTime.toLocaleTimeString(intlLocale(locale), {
		hour: "numeric",
		minute: "numeric",
		timeZone: "UTC"
	});

	const hourHand = theirTime.getUTCHours() % 12 || 12;
	const ClockIcon = clockIcons[hourHand] || Clock4;

	return (
		<Tooltip>
			<TooltipTrigger asChild>
				<div className="pointer-events-auto flex items-center gap-2">
					<ClockIcon className="size-4" />
					<span data-sensitive className="font-montserrat font-semibold text-shadow-brand">
						{formattedDiff}
					</span>
				</div>
			</TooltipTrigger>
			<TooltipContent>
				<SensitiveText i18nKey="its_time_for_name" sensitive={{ time: formattedTime, name: displayName }} />
			</TooltipContent>
		</Tooltip>
	);
};
