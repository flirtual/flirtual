import { MoveLeft } from "lucide-react";
import { useState } from "react";
import { useTranslation } from "react-i18next";
import { keys, shuffle } from "remeda";

import { ButtonLink } from "~/components/button";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import { InputLabel, InputSwitch } from "~/components/inputs";
import { updateProfilePersonalityMutation } from "~/generated/api/@tanstack/react-query.gen";
import { useProfileMutation } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useNavigate } from "~/i18n";

import { usePersonality } from "../../settings/(profile)/personality/form";
import { isLastFinishStep, nextFinishStepUrl, previousFinishStepUrl } from "../navigation";

export const Finish4Form: React.FC = () => {
	const navigate = useNavigate();
	const { t } = useTranslation();

	const { user } = useSession();
	const personality = usePersonality();
	const updatePersonality = useProfileMutation(user.id, updateProfilePersonalityMutation());

	const [questions] = useState(() => shuffle(keys(personality)));

	return (
		<Form
			className="flex flex-col gap-8"
			fields={personality}
			requireChange={false}
			onSubmit={async (body) => {
				await updatePersonality.mutateAsync({ path: { user_id: user.id }, body });
				await navigate(nextFinishStepUrl("personality", user));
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
					<div className="flex justify-end gap-2">
						<ButtonLink
							className="flex w-fit flex-row gap-2 opacity-75"
							href={previousFinishStepUrl("personality")}
							kind="tertiary"
							size="sm"
						>
							<MoveLeft className="size-5" />
							<span>{t("back")}</span>
						</ButtonLink>
						<FormButton className="min-w-36" size="sm">
							{isLastFinishStep("personality") ? t("finish") : undefined}
						</FormButton>
					</div>
				</>
			)}
		</Form>
	);
};
