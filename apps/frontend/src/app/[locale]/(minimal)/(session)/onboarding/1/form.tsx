import type { FC } from "react";
import { useTranslation } from "react-i18next";

import { apiErrorCode, updateUser } from "@flirtual/api-client";
import { updateProfileMutation } from "@flirtual/api-client/react-query";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import {
	InputDateSelect,
	InputLabel,
	InputLabelHint,
	InputSwitch
} from "~/components/inputs";
import { InputCountrySelect, InputGenderSelect } from "~/components/inputs/specialized";
import { useApplyGeolocation } from "~/components/inputs/specialized/geolocation-input";
import { InputTimezoneSelect } from "~/components/inputs/specialized/timezone-select";
import { endOfYear, toLocalDateString } from "~/date";
import { timezones } from "~/features";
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
				bornAt: user.born_at
					? new Date(user.born_at.replaceAll("-", "/"))
					: new Date(),
				country: profile.country ?? country ?? null,
				timezone: profile.timezone ?? browserTimezone,
				genders: profile.genders,
				geolocation: true
			}}
			className="flex flex-col gap-8"
			requireChange={false}
			onSubmit={async ({ bornAt, geolocation, ...values }) => {
				// Not awaited: finding a location can take 30 seconds, and the browser's prompt has no time limit.
				void applyGeolocation(geolocation).catch(toasts.addError);

				await Promise.all([
					updateUser({
						path: { user_id: user.id },
						body: { born_at: toLocalDateString(bornAt), required: ["born_at"] }
					}),
					updateProfile.mutateAsync({
						path: { profile_id: user.id },
						body: {
							country: values.country ?? null,
							timezone: values.timezone ?? null,
							genders: values.genders
						}
					})
				])
					.then(async () => {
						await invalidate({ queryKey: sessionKey() });
						navigate(urls.onboarding(2));
					})
					.catch((reason) => {
						if (apiErrorCode(reason) === "banned_underage") {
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
