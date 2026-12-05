import { useTranslation } from "react-i18next";

import type { Privacy } from "@flirtual/api-client";
import { InputSelect } from "~/components/inputs";
import type { InputSelectProps } from "~/components/inputs";

export type PrivacyOption = Privacy["kinks"];
const privacyOptions = ["everyone", "matches", "me"] as const satisfies ReadonlyArray<PrivacyOption>;

export const InputPrivacySelect: React.FC<
	Omit<InputSelectProps<PrivacyOption>, "options">
> = (props) => {
	const { t } = useTranslation();

	return (
		<InputSelect
			{...props}
			options={privacyOptions.map((option) => ({
				id: option,
				name: t(({
					everyone: "anyone_on_flirtual",
					matches: "matches_only",
					me: "just_me"
				} as const)[option])
			}))}
		/>
	);
};
