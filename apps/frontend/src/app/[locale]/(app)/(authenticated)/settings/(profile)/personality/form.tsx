import { useState } from "react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { keys, pick, shuffle } from "remeda";

import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import { InputLabel, InputSwitch } from "~/components/inputs";
import { updateProfilePersonalityMutation } from "~/generated/api/@tanstack/react-query.gen";
import { useOwnProfile, useProfileMutation } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";

// The signed-in profile's answers to the personality questions, by question.
// eslint-disable-next-line react-refresh/only-export-components
export function usePersonality() {
	const { user } = useSession();
	const profile = useOwnProfile(user.id);

	return pick(profile, [
		"question0",
		"question1",
		"question2",
		"question3",
		"question4",
		"question5",
		"question6",
		"question7",
		"question8"
	]);
}

export const PersonalityForm: FC = () => {
	const session = useSession();
	const { user } = session;

	const personality = usePersonality();
	const updatePersonality = useProfileMutation(user.id, updateProfilePersonalityMutation());

	const toasts = useToast();
	const { t } = useTranslation();

	const [questions] = useState(() => shuffle(keys(personality)));

	return (
		<Form
			className="flex flex-col gap-8"
			fields={personality}
			onSubmit={async (body) => {
				await updatePersonality.mutateAsync({ path: { user_id: user.id }, body });
				toasts.add(t("saved_personality"));
			}}
		>
			{({ FormField }) => (
				<>
					<InputLabel>
						{t("personality_hint")}
					</InputLabel>
					{questions.map((name) => (
						<FormField key={name} name={name}>
							{(field) => (
								<div className="flex items-center justify-between gap-4">
									<InputLabel {...field.labelProps} inline>
										{t(`personality_questions.${Number.parseInt(name.slice(-1))}` as any)}
									</InputLabel>
									<InputSwitch {...field.props} deselectable />
								</div>
							)}
						</FormField>
					))}
					<FormButton>{t("update")}</FormButton>
				</>
			)}
		</Form>
	);
};
