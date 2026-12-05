import { MoveLeft, Search } from "lucide-react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";

import { ButtonLink } from "~/components/button";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import { InputLabel, InputText } from "~/components/inputs";
import { customInterests as customInterestsEnabled } from "~/features";
import { updateProfileMutation } from "~/generated/api/@tanstack/react-query.gen";
import { useOwnProfile, useProfileMutation } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useNavigate } from "~/i18n";

import {
	InterestSelectCount,
	InterestSelectCustomInput,
	InterestSelectList,
	maximumInterests
} from "../../settings/(profile)/interests/form";
import { isLastFinishStep, nextFinishStepUrl, previousFinishStepUrl } from "../navigation";

export const Finish3Form: FC = () => {
	const { user } = useSession();
	const profile = useOwnProfile(user.id);
	const updateProfile = useProfileMutation(user.id, updateProfileMutation());
	const toasts = useToast();
	const navigate = useNavigate();
	const { t } = useTranslation();

	return (
		<Form
			fields={{
				filter: "",
				defaultInterests: profile.interests,
				customInterests: customInterestsEnabled ? profile.custom_interests : []
			}}
			className="flex flex-col gap-8"
			requireChange={false}
			onSubmit={async ({ defaultInterests, customInterests }) => {
				await updateProfile.mutateAsync({
					path: { user_id: user.id },
					body: { custom_interests: customInterests, interests: defaultInterests }
				})
					.then(() => {
						return navigate(nextFinishStepUrl("interests", user));
					})
					.catch(toasts.addError);
			}}
		>
			{({
				FormField,
				fields: {
					filter: {
						props: { value: filter }
					},
					defaultInterests,
					customInterests
				}
			}) => {
				const totalInterests
					= defaultInterests.props.value.length
						+ customInterests.props.value.length;

				return (
					<>
						<InputLabel>
							<span>
								{t("interests_hint")}
								{customInterestsEnabled && (
									<span className="sentence-space">
										{t("interests_hint_custom_interests")}
									</span>
								)}
							</span>
						</InputLabel>
						<FormField name="filter">
							{(field) => (
								<InputText
									{...field.props}
									Icon={Search}
									placeholder={t("search_interests")}
								/>
							)}
						</FormField>
						<FormField name="defaultInterests">
							{({ props: { value, onChange } }) => (
								<InterestSelectList
									maximum={
										maximumInterests - customInterests.props.value.length
									}
									filter={filter}
									selected={value}
									onSelected={(newValues) => {
										if (
											totalInterests >= maximumInterests
											&& newValues.length >= value.length
										)
											return toasts.add({
												type: "warning",
												value: t("interests_limit_reached")
											});

										onChange(newValues);
									}}
								/>
							)}
						</FormField>
						{customInterestsEnabled && (
							<FormField name="customInterests">
								{({ props: { value, onChange } }) => (
									<InterestSelectCustomInput
										value={value}
										onChange={(newValues) => {
											if (
												totalInterests >= maximumInterests
												&& newValues.length >= value.length
											)
												return toasts.add({
													type: "warning",
													value: t("interests_limit_reached")
												});

											onChange(newValues);
										}}
									/>
								)}
							</FormField>
						)}
						<div className="flex justify-end gap-2">
							<ButtonLink
								className="flex w-fit flex-row gap-2 opacity-75"
								href={previousFinishStepUrl("interests")}
								kind="tertiary"
								size="sm"
							>
								<MoveLeft className="size-5" />
								<span>{t("back")}</span>
							</ButtonLink>
							<FormButton className="min-w-36" size="sm">
								{isLastFinishStep("interests") ? t("finish") : undefined}
							</FormButton>
						</div>
						<InterestSelectCount
							className="mb-11 desktop:mb-0"
							current={totalInterests}
							maximum={maximumInterests}
						/>
					</>
				);
			}}
		</Form>
	);
};
