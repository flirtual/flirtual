import type { FC } from "react";
import { Trans, useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";

import { CustomWeightSteps } from "~/api/user/profile";
import { FormButton } from "~/components/forms/button";
import { InputLabel, InputLabelHint, InputSwitch } from "~/components/inputs";
import { Slider } from "~/components/inputs/slider";
import { InputTimezoneSelect } from "~/components/inputs/specialized";
import { useApplyGeolocation, useGeolocationError } from "~/components/inputs/specialized/geolocation-input";
import { timezones } from "~/features";
import {
	updateProfileCustomWeightsMutation,
	updateProfileMutation
} from "~/generated/api/@tanstack/react-query.gen";
import { useOwnProfile, useProfileMutation } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useBrowserTimezone } from "~/hooks/use-timezone";
import { useToast } from "~/hooks/use-toast";

import { commonComponents } from "./common";
import { NewsForm } from "./form";

export const Location2025: FC<{ onSaved?: () => void }> = ({ onSaved }) => {
	const { t } = useTranslation();
	const toasts = useToast();
	const { user } = useSession();

	const profile = useOwnProfile(user.id);
	const updateProfile = useProfileMutation(user.id, updateProfileMutation());
	const updateCustomWeights = useProfileMutation(user.id, updateProfileCustomWeightsMutation());

	const applyGeolocation = useApplyGeolocation();
	const geolocationError = useGeolocationError();

	const browserTimezone = useBrowserTimezone();

	return (
		<Trans
			components={{
				...commonComponents,
				form: (
					<NewsForm
						fields={{
							timezone: profile.timezone ?? browserTimezone,
							weightLocation: profile.custom_weights?.location ?? 1,
							geolocation: true
						}}
						className="mt-2 flex flex-col gap-6"
						onSubmit={async ({ timezone, weightLocation, geolocation }) => {
							await Promise.all([
								updateProfile.mutateAsync({
									path: { user_id: user.id },
									body: { timezone: timezone ?? null }
								}),
								updateCustomWeights.mutateAsync({
									path: { user_id: user.id },
									body: { custom_weights: { location: weightLocation } }
								}),
								applyGeolocation(geolocation).catch(geolocationError)
							]);
							toasts.add(t("saved"));
							onSaved?.();
						}}
					>
						{({ FormField }) => (
							<>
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
								<FormField name="weightLocation">
									{({ labelProps, props: { value, onChange, ...props } }) => (
										<>
											<InputLabel
												{...labelProps}
												hint={(
													<InputLabelHint
														className={twMerge(
															"ml-auto",
															value === 0 ? "text-red-500!" : ""
														)}
													>
														{t("number_multiplier", { number: value })}
													</InputLabelHint>
												)}
											>
												{t("news.2025_location.location_priority")}
											</InputLabel>
											<InputLabelHint className="-mt-2">
												{t("news.2025_location.location_priority_help")}
											</InputLabelHint>
											<Slider
												{...props}
												steps={CustomWeightSteps}
												value={[value]}
												onValueChange={(values) => onChange(values[0]!)}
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
			i18nKey="news.2025_location.body"
		/>
	);
};
