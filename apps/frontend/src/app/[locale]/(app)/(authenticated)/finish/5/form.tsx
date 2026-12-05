import { MoveLeft } from "lucide-react";
import { useTranslation } from "react-i18next";

import { ButtonLink } from "~/components/button";
import { ConnectionError } from "~/components/connection-error";
import { Form, FormButton } from "~/components/forms";
import { AddConnectionButton } from "~/components/forms/add-connection-button";
import { FaceTimeIcon, VRChatIcon } from "~/components/icons";
import { InputText } from "~/components/inputs";
import { connectionProvider } from "~/features";
import { updateProfileMutation } from "~/generated/api/@tanstack/react-query.gen";
import { useDevice } from "~/hooks/use-device";
import { useOwnProfile, useProfileMutation } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useNavigate } from "~/i18n";

import { nextFinishStepUrl, previousFinishStepUrl } from "../navigation";

export const Finish5Form: React.FC = () => {
	const { vision } = useDevice();
	const navigate = useNavigate();
	const { user } = useSession();
	const profile = useOwnProfile(user.id);
	const updateProfile = useProfileMutation(user.id, updateProfileMutation());
	const { t } = useTranslation();

	return (
		<>
			<ConnectionError />
			<div className="flex flex-col gap-4">
				<div>
					<span className="flex text-xl">{t("connections_heading")}</span>
					<span className="text-black-50 dark:text-white-50 vision:text-white-50">{t("connections_privacy")}</span>
				</div>
				<Form
					fields={{
						vrchat: profile.vrchat_name || "",
						facetime: profile.facetime || ""
					}}
					className="flex flex-col gap-8"
					requireChange={false}
					onSubmit={async ({ vrchat, facetime }, form) => {
						await updateProfile.mutateAsync({
							path: { user_id: user.id },
							body: {
								vrchat: form.fields.vrchat.changed ? vrchat.trim() : undefined,
								facetime: facetime.trim() || null
							}
						});

						navigate(nextFinishStepUrl("connections", user));
					}}
				>
					{({ FormField }) => (
						<>
							<div className="grid gap-4 wide:grid-cols-2">
								<AddConnectionButton type="discord" />
								{connectionProvider("vrchat") && (
									<FormField name="vrchat">
										{(field) => (
											<InputText
												Icon={VRChatIcon}
												iconClassName="size-6.5"
												iconColor="#095d6a"
												placeholder={t("vrchat")}
												{...field.props}
											/>
										)}
									</FormField>
								)}
								<AddConnectionButton type="meta" />
								{vision && user.tags?.includes("debugger") && (
									<FormField
										name="facetime"
									>
										{(field) => (
											<InputText
												Icon={FaceTimeIcon}
												iconColor="#34da4f"
												placeholder={t("facetime_number")}
												{...field.props}
											/>
										)}
									</FormField>
								)}
							</div>
							<div className="flex justify-end gap-2">
								<ButtonLink
									className="flex w-fit flex-row gap-2 opacity-75"
									href={previousFinishStepUrl("connections")}
									kind="tertiary"
									size="sm"
								>
									<MoveLeft className="size-5" />
									<span>{t("back")}</span>
								</ButtonLink>
								<FormButton className="min-w-36" size="sm">
									{t("finish")}
								</FormButton>
							</div>
						</>
					)}
				</Form>
			</div>
		</>
	);
};
