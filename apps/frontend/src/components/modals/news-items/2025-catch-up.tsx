import type { FC } from "react";
import { Trans, useTranslation } from "react-i18next";

import { ProfileRelationshipList } from "~/api/user/profile";
import { FormButton } from "~/components/forms/button";
import { InputLabel } from "~/components/inputs";
import { InputCheckboxList } from "~/components/inputs/checkbox-list";
import { updateProfileMutation } from "~/generated/api/@tanstack/react-query.gen";
import { useOwnProfile, useProfileMutation } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";

import { commonComponents } from "./common";
import { NewsForm } from "./form";

export const CatchUp2025: FC<{ onSaved?: () => void }> = () => {
	const { t } = useTranslation();
	const toasts = useToast();
	const { user } = useSession();
	const profile = useOwnProfile(user.id);
	const updateProfile = useProfileMutation(user.id, updateProfileMutation());

	return (
		<Trans
			components={{
				...commonComponents,
				form: (
					<NewsForm
						fields={{
							relationship_types: profile.relationship_types
						}}
						className="mb-2 flex flex-col gap-6"
						onSubmit={async (values) => {
							await updateProfile.mutateAsync({
								path: { user_id: user.id },
								body: {
									required: ["relationship_types"],
									relationship_types: values.relationship_types
								}
							});
							toasts.add(t("saved"));
						}}
					>
						{({ FormField }) => (
							<>
								<FormField name="relationship_types">
									{(field) => (
										<>
											<InputLabel>{t("im_open_to")}</InputLabel>
											<InputCheckboxList
												{...field.props}
												items={ProfileRelationshipList.map((item) => ({
													key: item,
													label: t(({
														serious: "serious_dating_hint",
														vr: "casual_dating_hint",
														hookups: "hookups_hint",
														friends: "new_friends"
													} as const)[item])
												}))}
											/>
										</>
									)}
								</FormField>
								<FormButton>{t("save")}</FormButton>
							</>
						)}
					</NewsForm>
				)
			}}
			i18nKey="news.2025_catch_up.body"
		/>
	);
};
