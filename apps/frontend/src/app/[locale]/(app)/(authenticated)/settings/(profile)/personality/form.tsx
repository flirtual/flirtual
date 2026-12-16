import { useMutation, useSuspenseQuery } from "@tanstack/react-query";
import { useState } from "react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { keys, shuffle } from "remeda";

import { getProfilePersonalityOptions, updateProfilePersonalityMutation } from "@flirtual/api-client/react-query";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import { InputLabel, InputSwitch } from "~/components/inputs";
import { profileChanged } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { invalidate } from "~/query";

const personalityOptions = (userId: string) => getProfilePersonalityOptions({ path: { profile_id: userId } });

// The signed-in profile's answers to the personality questions, by question.
// eslint-disable-next-line react-refresh/only-export-components
export function usePersonality() {
	const { user } = useSession();
	return useSuspenseQuery(personalityOptions(user.id)).data;
}

// Saves the answers, then refetches them and the profile, whose scores they change.
// eslint-disable-next-line react-refresh/only-export-components
export function useUpdatePersonality(userId: string) {
	return useMutation({
		...updateProfilePersonalityMutation(),
		onSuccess: () => Promise.all([
			invalidate({ queryKey: personalityOptions(userId).queryKey }),
			profileChanged(userId)
		])
	});
}

export const PersonalityForm: FC = () => {
	const session = useSession();
	const { user } = session;

	const personality = usePersonality();
	const updatePersonality = useUpdatePersonality(user.id);

	const toasts = useToast();
	const { t } = useTranslation();

	const [questions] = useState(() => shuffle(keys(personality)));

	return (
		<Form
			className="flex flex-col gap-8"
			fields={personality}
			onSubmit={async (body) => {
				await updatePersonality.mutateAsync({ path: { profile_id: user.id }, body });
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
