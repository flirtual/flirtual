import { useTranslation } from "react-i18next";

import { mascot } from "~/brand";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import {
	InputLabel,
	InputSelect,
	InputSwitch
} from "~/components/inputs";
import { snowfallOptions, snowfallSeason, useSnowfall } from "~/components/snowfall";
import { fun } from "~/features";
import { usePreferences } from "~/hooks/use-preferences";
import { useToast } from "~/hooks/use-toast";
import { useLocale } from "~/i18n";
import { intlLocale } from "~/i18n/languages";

export const FunForm: React.FC = () => {
	const toasts = useToast();
	const { t } = useTranslation();
	const [locale] = useLocale();

	const [assistantVisible, setAssistantVisible] = usePreferences<boolean>("assistant_visible");
	const [, setAssistantPosition] = usePreferences(
		"assistant_position",
		{
			top: "auto",
			right: 20,
			bottom: 20,
			left: "auto"
		} as {
			top: number | string;
			right: number | string;
			bottom: number | string;
			left: number | string;
		}
	);
	const [, setAssistantDialogueIndex] = usePreferences(
		"assistant_dialogue_index",
		0
	);

	const [rankedMode, setRankedMode] = usePreferences<boolean>("ranked_mode");

	const { snowfall, setSnowfall } = useSnowfall();

	const dayFormatter = new Intl.DateTimeFormat(intlLocale(locale), { month: "short", day: "numeric" });
	const seasonDates = [snowfallSeason.start, snowfallSeason.end]
		.map(({ month, day }) => dayFormatter.format(new Date(2000, month, day)))
		.join(" – ");

	return (
		<Form
			fields={{
				assistant: assistantVisible === true,
				ranked: rankedMode === true,
				snowfall
			}}
			className="flex flex-col gap-8"
			onSubmit={async ({ assistant, ranked, snowfall }) => {
				if (assistant && !assistantVisible) {
					setAssistantVisible(true);
					setAssistantPosition(null);
				}
				else if (!assistant && assistantVisible) {
					setAssistantVisible(null);
					setAssistantPosition(null);
					setAssistantDialogueIndex(null);
				}

				setRankedMode(ranked);
				setSnowfall(snowfall);

				toasts.add(t("have_fun"));
			}}
		>
			{({ FormField }) => (
				<>
					{fun.includes("snowfall") && (
						<FormField name="snowfall">
							{(field) => (
								<>
									<InputLabel
										{...field.labelProps}
										inline
									>
										{t("snowfall")}
									</InputLabel>
									<InputSelect
										{...field.props}
										options={snowfallOptions.map((id) => {
											const name = t(`snowfall_option_${id}`);
											return { id, name: id === "auto" ? `${name} (${seasonDates})` : name };
										})}
									/>
								</>
							)}
						</FormField>
					)}
					{mascot && fun.includes("assistant") && (
						<FormField name="assistant">
							{(field) => (
								<>
									<InputLabel
										{...field.labelProps}
										inline
										hint={t("april_fools_year", { year: 2025 })}
									>
										{t("enable_assistant")}
									</InputLabel>
									<InputSwitch {...field.props} />
								</>
							)}
						</FormField>
					)}
					{fun.includes("ranked") && (
						<FormField name="ranked">
							{(field) => (
								<>
									<InputLabel
										{...field.labelProps}
										inline
										hint={t("april_fools_year", { year: 2024 })}
									>
										{t("enable_ranked_mode")}
									</InputLabel>
									<InputSwitch {...field.props} />
								</>
							)}
						</FormField>
					)}
					<FormButton>{t("update")}</FormButton>
				</>
			)}
		</Form>
	);
};
