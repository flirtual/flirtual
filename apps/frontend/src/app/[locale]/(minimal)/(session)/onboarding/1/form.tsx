import type { FC } from "react";
import { useTranslation } from "react-i18next";

import { isWretchError } from "~/api/common";
import { User } from "~/api/user";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import {
	InputDateSelect,
	InputLabel,
	InputLabelHint,
	InputSwitch
} from "~/components/inputs";
import { InputCountrySelect, InputGenderSelect } from "~/components/inputs/specialized";
import { useApplyGeolocation, useGeolocationError } from "~/components/inputs/specialized/geolocation-input";
import { InputTimezoneSelect } from "~/components/inputs/specialized/timezone-select";
import { endOfYear, toLocalDateString } from "~/date";
import { timezones } from "~/features";
import { updateProfileMutation } from "~/generated/api/@tanstack/react-query.gen";
import { useConfig } from "~/hooks/use-config";
import { useOwnProfile, useProfileMutation } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useBrowserTimezone } from "~/hooks/use-timezone";
import { useToast } from "~/hooks/use-toast";
import { useNavigate } from "~/i18n";
import { useOptimisticRoute } from "~/preload";
import { invalidate, sessionKey } from "~/query";
import { urls } from "~/urls";

export const Onboarding1Form: FC = () => {
	const { user } = useSession();
	const profile = useOwnProfile(user.id);
	const updateProfile = useProfileMutation(user.id, updateProfileMutation());
	const geolocationError = useGeolocationError();

	const { t } = useTranslation();
	const navigate = useNavigate();
	const toasts = useToast();

	const { country } = useConfig();

	const applyGeolocation = useApplyGeolocation();

	const browserTimezone = useBrowserTimezone();

	useOptimisticRoute(urls.onboarding(2));

	return (
		<Form
			fields={{
				bornAt: user.bornAt
					? new Date(user.bornAt.replaceAll("-", "/"))
					: new Date(),
				country: profile.country ?? country ?? null,
				timezone: profile.timezone ?? browserTimezone,
				genders: profile.genders,
				geolocation: true
			}}
			className="flex flex-col gap-8"
			requireChange={false}
			onSubmit={async ({ bornAt, geolocation, ...values }) => {
				await Promise.all([
					User.update(user.id, {
						bornAt: toLocalDateString(bornAt),
						required: ["bornAt"]
					}),
					updateProfile.mutateAsync({
						path: { user_id: user.id },
						body: {
							country: values.country ?? null,
							timezone: values.timezone ?? null,
							genders: values.genders
						}
					}),
					applyGeolocation(geolocation).catch(geolocationError)
				])
					.then(async () => {
						await invalidate({ queryKey: sessionKey() });
						navigate(urls.onboarding(2));
					})
					.catch((reason) => {
						if (isWretchError(reason) && reason.json?.error === "banned_underage") {
							window.location.href = urls.verifyAge;
							return;
						}
						throw reason;
					});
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
									disabled={!!user.bornAt && !!user.tags?.includes("dob_locked")}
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
								<InputLabel {...field.labelProps}>{t("my_gender")}</InputLabel>
								<InputGenderSelect {...field.props} />
							</>
						)}
					</FormField>
					<FormField name="country">
						{(field) => (
							<>
								<InputLabel hint={t("optional")}>{t("country")}</InputLabel>
								<InputCountrySelect {...field.props} prefer={country ?? "us"} />
							</>
						)}
					</FormField>
					{timezones && (
						<FormField name="timezone">
							{(field) => (
								<>
									<InputLabel hint={t("optional")}>{t("timezone")}</InputLabel>
									<InputLabelHint className="-mt-2">
										{t("timezone_hint")}
									</InputLabelHint>
									<InputTimezoneSelect {...field.props} />
								</>
							)}
						</FormField>
					)}
					<FormField name="geolocation">
						{(field) => (
							<>
								<InputLabel>{t("enable_distance_matchmaking")}</InputLabel>
								<InputLabelHint className="-mt-2">
									{t("geolocation_hint")}
									<details>
										<summary className="text-pink opacity-75 transition-opacity hover:cursor-pointer hover:opacity-100">
											{t("privacy")}
										</summary>
										{t("geolocation_privacy_details")}
									</details>
								</InputLabelHint>
								<InputSwitch {...field.props} />
							</>
						)}
					</FormField>
					<FormButton className="ml-auto min-w-36" size="sm" />
				</>
			)}
		</Form>
	);
};
