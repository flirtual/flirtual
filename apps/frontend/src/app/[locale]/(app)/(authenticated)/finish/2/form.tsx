import { useSuspenseQuery } from "@tanstack/react-query";
import { CheckCircle2, MoveLeft } from "lucide-react";
import type { FC } from "react";
import { Trans, useTranslation } from "react-i18next";

import { updateProfileMutation } from "@flirtual/api-client/react-query";
import { ProfileMonopolyList, ProfileRelationshipList } from "~/api/user/profile";
import { ButtonLink } from "~/components/button";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import {
	InputAutocomplete,
	InputLabel,
	InputSelect
} from "~/components/inputs";
import { InputCheckboxList } from "~/components/inputs/checkbox-list";
import { InputLanguageAutocomplete } from "~/components/inputs/specialized";
import { sexualitiesOptions } from "~/data";
import { useOwnProfile, useProfileMutation } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useLocale, useNavigate } from "~/i18n";

import { nextFinishStepUrl, previousFinishStepUrl } from "../navigation";

export const Finish2Form: FC = () => {
	const [locale] = useLocale();
	const { data: sexualities } = useSuspenseQuery(sexualitiesOptions({ locale }));

	const { user } = useSession();
	const profile = useOwnProfile(user.id);
	const updateProfile = useProfileMutation(user.id, updateProfileMutation());
	const { t } = useTranslation();

	const navigate = useNavigate();

	return (
		<Form
			fields={{
				relationshipTypes: profile.relationship_types,
				monopoly: profile.monopoly,
				languages: profile.languages,
				sexualities: profile.sexualities ?? []
			}}
			className="flex flex-col gap-8"
			requireChange={false}
			onSubmit={async (values) => {
				await updateProfile.mutateAsync({
					path: { profile_id: user.id },
					body: {
						relationship_types: values.relationshipTypes,
						monopoly: values.monopoly ?? null,
						languages: values.languages,
						sexualities: values.sexualities
					}
				});

				navigate(nextFinishStepUrl("details", user));
			}}
		>
			{({ FormField }) => (
				<>
					<div className="flex flex-col">
						<div className="flex gap-4 pb-6 desktop:pb-6">
							<CheckCircle2 className="mt-1.5 size-7 shrink-0 text-pink" />
							<span>
								<Trans i18nKey={user.email_confirmed_at ? "finish_visible_notice" : "finish_ready_notice"} />
							</span>
						</div>
						<hr className="border-t-2 border-white-30 dark:border-black-60" />
					</div>
					<FormField name="relationshipTypes">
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
					<FormField name="sexualities">
						{(field) => (
							<>
								<InputLabel>{t("sexuality")}</InputLabel>
								<InputAutocomplete
									{...field.props}
									options={sexualities.map((sexuality) => {
										const { id, name, definition, definition_link: definitionLink } = sexuality;

										return {
											key: id,
											label: name ?? id,
											definition,
											definitionLink
										};
									})}
									limit={3}
									placeholder={t("select_your_sexualities")}
								/>
							</>
						)}
					</FormField>
					<FormField name="monopoly">
						{(field) => (
							<>
								<InputLabel>{t("relationship_type")}</InputLabel>
								<InputSelect
									{...field.props}
									optional
									options={ProfileMonopolyList.map((value) => ({
										id: value,
										name: t(value)
									}))}
								/>
							</>
						)}
					</FormField>
					<FormField name="languages">
						{(field) => (
							<>
								<InputLabel>{t("language")}</InputLabel>
								<InputLanguageAutocomplete limit={5} {...field.props} />
							</>
						)}
					</FormField>
					<div className="flex justify-end gap-2">
						<ButtonLink
							className="flex w-fit flex-row gap-2 opacity-75"
							href={previousFinishStepUrl("details")}
							kind="tertiary"
							size="sm"
						>
							<MoveLeft className="size-5" />
							<span>{t("back")}</span>
						</ButtonLink>
						<FormButton className="min-w-36" size="sm" />
					</div>
				</>
			)}
		</Form>
	);
};
