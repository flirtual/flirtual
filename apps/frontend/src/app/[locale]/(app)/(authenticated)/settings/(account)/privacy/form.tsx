import { useMutation, useSuspenseQuery } from "@tanstack/react-query";
import { HelpCircle } from "lucide-react";
import { useTranslation } from "react-i18next";

import { getPreferencesOptions, getPreferencesQueryKey, updatePreferencesMutation } from "@flirtual/api-client/react-query";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import { InlineLink } from "~/components/inline-link";
import { InputLabel, InputLabelHint, InputSwitch } from "~/components/inputs";
import { InputPrivacySelect } from "~/components/inputs/specialized";
import { personality } from "~/features";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { invalidate, mutate, sessionKey } from "~/query";
import { urls } from "~/urls";

export const PrivacyForm: React.FC = () => {
	const { user } = useSession();
	const toasts = useToast();
	const { t } = useTranslation();

	const path = { user_id: user.id };
	const { data: preferences } = useSuspenseQuery(getPreferencesOptions({ path }));
	const { preferences_id: _, ...privacy } = preferences.privacy!;
	const { mutateAsync: updatePreferences } = useMutation(updatePreferencesMutation());

	return (
		<Form
			className="flex flex-col gap-8"
			fields={privacy}
			onSubmit={async (body) => {
				const preferences = await updatePreferences({ path, body: { privacy: body } });
				toasts.add(t("saved_privacy"));

				await Promise.all([
					mutate(getPreferencesQueryKey({ path }), preferences),
					invalidate({ queryKey: sessionKey() })
				]);
			}}
		>
			{({ FormField }) => (
				<>
					{personality && (
						<FormField name="personality">
							{(field) => (
								<>
									<InputLabel inline hint={t("personality_privacy_hint")}>
										{t("personality_privacy")}
									</InputLabel>
									<InputPrivacySelect {...field.props} />
								</>
							)}
						</FormField>
					)}
					<FormField name="sexuality">
						{(field) => (
							<>
								<InputLabel inline hint={t("sexuality_privacy_hint")}>
									{t("sexuality_privacy")}
								</InputLabel>
								<InputPrivacySelect {...field.props} />
							</>
						)}
					</FormField>
					<FormField name="country">
						{(field) => (
							<>
								<InputLabel inline hint={t("country_privacy_hint")}>
									{t("country_privacy")}
								</InputLabel>
								<InputPrivacySelect {...field.props} />
							</>
						)}
					</FormField>
					{user.preferences?.nsfw && (
						<FormField name="kinks">
							{(field) => (
								<>
									<InputLabel inline hint={t("nsfw_privacy_hint")}>
										{t("nsfw_privacy")}
									</InputLabel>
									<InputPrivacySelect {...field.props} />
								</>
							)}
						</FormField>
					)}
					<FormField name="analytics">
						{(field) => (
							<>
								<InputLabel
									inline
									hint={(
										<InputLabelHint>
											<InlineLink
												className="flex w-fit items-center gap-2"
												href={urls.resources.privacyPolicy}
											>
												<HelpCircle className="w-4 shrink-0" />
												<span>{t("learn_more")}</span>
											</InlineLink>
										</InputLabelHint>
									)}
								>
									{t("analytics_opt_out")}
								</InputLabel>
								<InputSwitch {...field.props} value={!field.props.value} onChange={(value) => field.props.onChange(!value)} />
							</>
						)}
					</FormField>
					<FormButton>{t("update")}</FormButton>
				</>
			)}
		</Form>
	);
};
