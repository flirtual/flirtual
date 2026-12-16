import { useSuspenseQueries } from "@tanstack/react-query";
import type { FC } from "react";
import { useTranslation } from "react-i18next";

import { apiErrorCode, updateUser } from "@flirtual/api-client";
import { updateProfileMutation } from "@flirtual/api-client/react-query";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import { FormGameAutocomplete } from "~/components/forms/game-autocomplete";
import {
	InputAutocomplete,
	InputDateSelect,
	InputLabel,
	InputLabelHint,
	InputSwitch
} from "~/components/inputs";
import {
	InputCountrySelect,
	InputGenderSelect,
	InputGeolocation,
	InputLanguageAutocomplete,
	InputTimezoneSelect
} from "~/components/inputs/specialized";
import { platformsOptions, sexualitiesOptions } from "~/data";
import { endOfYear, toLocalDateString } from "~/date";
import { timezones, vrTags } from "~/features";
import { useOwnProfile, useProfileMutation } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useLocale } from "~/i18n";
import { urls } from "~/urls";

export const InfoForm: FC = () => {
	const { user } = useSession();
	const profile = useOwnProfile(user.id);
	const updateProfile = useProfileMutation(user.id, updateProfileMutation());
	const toasts = useToast();

	const [locale] = useLocale();
	const [{ data: platforms }, { data: sexualities }] = useSuspenseQueries({
		queries: [platformsOptions({ locale }), sexualitiesOptions({ locale })]
	});

	const { t } = useTranslation();

	return (
		<Form
			withGlobalId
			fields={{
				bornAt: user.born_at
					? new Date(user.born_at.replaceAll("-", "/"))
					: new Date(),
				new: profile.new ?? false,
				country: profile.country ?? null,
				timezone: profile.timezone ?? null,
				languages: profile.languages,
				genders: profile.genders,
				sexualities: profile.sexualities ?? [],
				platforms: profile.platforms,
				games: profile.games
			}}
			className="flex flex-col gap-8"
			onSubmit={async ({ bornAt, country, timezone, ...values }) => {
				const result = await Promise.all([
					updateUser({
						path: { user_id: user.id },
						body: { born_at: toLocalDateString(bornAt) }
					}),
					updateProfile.mutateAsync({
						path: { profile_id: user.id },
						body: {
							required: ["new"],
							country: country ?? null,
							timezone: timezone ?? null,
							...values
						}
					})
				]).catch((reason) => {
					if (apiErrorCode(reason) === "banned_underage") {
						window.location.href = urls.verifyAge;
						return;
					}
					throw reason;
				});

				if (!result) return;

				toasts.add(t("saved_info"));
			}}
		>
			{({ FormField }) => (
				<>
					<FormField name="bornAt">
						{(field) => (
							<>
								<InputLabel
									{...field.labelProps}
									className="flex-col desktop:flex-row"
								>
									{t("date_of_birth")}
								</InputLabel>
								<InputDateSelect
									{...field.props}
									disabled={!!user.born_at && !!user.tags?.includes("dob_locked")}
									max={endOfYear()}
									min={new Date("1900/01/01")}
									onDisabledClick={() => toasts.add({ type: "warning", value: t("dob_contact_to_correct") })}
								/>
							</>
						)}
					</FormField>
					<FormField name="genders">
						{(field) => (
							<>
								<InputLabel {...field.labelProps}>{t("gender")}</InputLabel>
								<InputGenderSelect {...field.props} />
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
											label: name,
											definition,
											definitionLink
										};
									})}

									limit={3}
									placeholder={t("select_your_sexualities")}
									value={field.props.value || []}
								/>
							</>
						)}
					</FormField>
					<FormField name="country">
						{(field) => (
							<>
								<InputLabel>{t("country")}</InputLabel>
								<InputCountrySelect {...field.props} />
							</>
						)}
					</FormField>
					{timezones && (
						<FormField name="timezone">
							{(field) => (
								<>
									<InputLabel>{t("timezone")}</InputLabel>
									<InputLabelHint className="-mt-2">
										{t("timezone_hint")}
									</InputLabelHint>
									<InputTimezoneSelect {...field.props} />
								</>
							)}
						</FormField>
					)}
					<div className="flex flex-col gap-2">
						<InputLabel>{t("geolocation")}</InputLabel>
						<InputLabelHint className="-mt-2">
							{t("geolocation_hint")}
							<details>
								<summary className="text-pink opacity-75 transition-opacity hover:cursor-pointer hover:opacity-100">
									{t("privacy")}
								</summary>
								{t("geolocation_privacy_details")}
							</details>
						</InputLabelHint>
						<InputGeolocation />
					</div>
					<FormField name="languages">
						{(field) => (
							<>
								<InputLabel>{t("language")}</InputLabel>
								<InputLanguageAutocomplete limit={5} {...field.props} />
							</>
						)}
					</FormField>
					{vrTags && (
						<>
							<FormField name="platforms">
								{(field) => (
									<>
										<InputLabel>{t("vr_setup")}</InputLabel>
										<InputAutocomplete
											{...field.props}
											options={platforms.map((platform) => {
												const { id, name, example } = platform;
												return {
													key: id,
													label: name,
													example
												};
											})}
											limit={8}
											placeholder={t("select_the_platforms_you_use")}
											value={field.props.value || []}
										/>
									</>
								)}
							</FormField>
							<FormField name="games">
								{() => (
									<>
										<InputLabel hint={t("up_to_number", { number: 5 })}>{t("vr_apps_games")}</InputLabel>
										<InputLabelHint className="-mt-2">
											{t("game_hint")}
										</InputLabelHint>
										<FormGameAutocomplete />
									</>
								)}
							</FormField>
							<FormField name="new">
								{(field) => (
									<>
										<InputLabel>{t("new_to_vr_question")}</InputLabel>
										<InputSwitch {...field.props} />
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
