import { useMutation, useSuspenseQuery } from "@tanstack/react-query";
import { useTranslation } from "react-i18next";

import { updatePreferencesMutation, updatePrivacyMutation, updateProfileMutation } from "@flirtual/api-client/react-query";
import { ProfileDomsubList } from "~/api/user/profile";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import {
	InputAutocomplete,
	InputLabel,
	InputRadioList,
	InputSwitch
} from "~/components/inputs";
import { InputPrivacySelect } from "~/components/inputs/specialized";
import { kinksOptions } from "~/data";
import { useOwnProfile, useProfileMutation } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useLocale } from "~/i18n";
import { invalidate, sessionKey } from "~/query";

export const NsfwForm: React.FC = () => {
	const { user } = useSession();
	const profile = useOwnProfile(user.id);
	const updateProfile = useProfileMutation(user.id, updateProfileMutation());
	const toasts = useToast();

	const { t } = useTranslation();
	const [locale] = useLocale();
	const { data: kinks } = useSuspenseQuery(kinksOptions({ locale }));
	const { mutateAsync: updatePreferences } = useMutation(updatePreferencesMutation());
	const { mutateAsync: updatePrivacy } = useMutation(updatePrivacyMutation());

	return (
		<Form
			fields={{
				nsfw: user.preferences?.nsfw ?? false,
				domsub: profile.domsub ?? undefined,
				kinks: profile.kinks ?? [],
				kinksPrivacy: user.preferences?.privacy.kinks ?? "everyone"
			}}
			className="flex flex-col gap-8"
			onSubmit={async ({ domsub, kinks, kinksPrivacy, nsfw }) => {
				await Promise.all([
					updateProfile.mutateAsync({
						path: { user_id: user.id },
						body: { domsub: domsub ?? null, kinks }
					}),
					updatePreferences({ path: { user_id: user.id }, body: { nsfw } }),
					updatePrivacy({ path: { preferences_id: user.id }, body: { kinks: kinksPrivacy } })
				]);

				toasts.add(t("saved_nsfw"));

				await Promise.all([
					invalidate({ queryKey: sessionKey() }),
					invalidate({ queryKey: ["user"], exact: false })
				]);
			}}
		>
			{({ FormField, fields }) => (
				<>
					<FormField name="nsfw">
						{(field) => (
							<>
								<InputLabel
									{...field.labelProps}
									inline
									hint={t("show_nsfw_hint")}
								>
									{t("show_nsfw")}
								</InputLabel>
								<InputSwitch {...field.props} />
							</>
						)}
					</FormField>
					{fields.nsfw.props.value && (
						<>
							<FormField name="domsub">
								{(field) => (
									<>
										<InputLabel {...field.labelProps}>{t("i_am")}</InputLabel>
										<InputRadioList
											{...field.props}
											items={ProfileDomsubList.map((value) => ({
												key: value,
												label: t(value)
											}))}
										/>
									</>
								)}
							</FormField>
							<FormField name="kinks">
								{(field) => (
									<>
										<InputLabel {...field.labelProps}>{t("kinks")}</InputLabel>
										<InputAutocomplete
											{...field.props}
											options={kinks.map(({ id, name, definition_link: definitionLink }) => {
												return {
													key: id,
													label: name,
													definitionLink
												};
											})}
											limit={8}
										/>
									</>
								)}
							</FormField>
							<FormField name="kinksPrivacy">
								{(field) => (
									<>
										<InputLabel inline hint={t("nsfw_privacy_hint")}>
											{t("nsfw_privacy")}
										</InputLabel>
										<InputPrivacySelect {...field.props} />
									</>
								)}
							</FormField>
						</>
					)}
					<FormButton>{t("update")}</FormButton>
				</>
			)}
		</Form>
	);
};
