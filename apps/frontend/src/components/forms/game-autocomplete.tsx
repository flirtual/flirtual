import type { FC } from "react";
import { useTranslation } from "react-i18next";

import { InputAutocomplete } from "~/components/inputs";
import { useGameOptions } from "~/hooks/use-game-stores";
import type { FormFieldsDefault } from "~/hooks/use-input-form";
import { useFormContext } from "~/hooks/use-input-form";

interface GameFields extends FormFieldsDefault {
	games: Array<string>;
	platforms: Array<string>;
}

export const FormGameAutocomplete: FC = () => {
	const { t } = useTranslation();

	const { fields } = useFormContext<GameFields>();
	const options = useGameOptions(fields.platforms.props.value);

	return (
		<InputAutocomplete
			{...fields.games.props}
			limit={5}
			options={options}
			placeholder={t("select_games")}
			value={fields.games.props.value || []}
		/>
	);
};
