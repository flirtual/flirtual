import { MoveRight } from "lucide-react";
import { useState } from "react";
import { Trans, useTranslation } from "react-i18next";
import { useSearchParams } from "react-router";

import { requestPasswordReset } from "@flirtual/api-client";
import { Button, ButtonLink } from "~/components/button";
import { Form, FormInputMessages } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import { InlineLink } from "~/components/inline-link";
import { InputLabel, InputText } from "~/components/inputs";
import { useSupport } from "~/hooks/use-support";
import { urls } from "~/urls";

import { ConfirmPasswordResetForm } from "./confirm-form";

export const ForgotPasswordForm: React.FC = () => {
	const { t } = useTranslation();

	const [success, setSuccess] = useState(false);
	const { available: supportAvailable, openSupport } = useSupport();

	const [searchParameters] = useSearchParams();
	const token = searchParameters.get("");
	if (token) return <ConfirmPasswordResetForm email={searchParameters.get("email") ?? ""} token={token} />;

	return (
		<Form
			fields={{
				email: ""
			}}
			className="flex flex-col gap-8"
			formErrorMessages={false}
			requireChange={["email"]}
			onSubmit={async ({ email }) => {
				await requestPasswordReset({ body: { email } });
				setSuccess(true);
			}}
		>
			{({ FormField, fields, errors }) =>
				success
					? (
							<>
								<p>
									<Trans
										components={{
											contact: <InlineLink href={urls.resources.contactDirect} />
										}}
										i18nKey="forgot_password_sent"
										values={{ email: fields.email.props.value }}
									/>
								</p>
								<div className="flex gap-2">
									<ButtonLink className="min-w-44" href={urls.login()} size="sm">{t("login")}</ButtonLink>
									{supportAvailable && (
										<Button
											className="flex w-fit flex-row gap-2 opacity-75"
											kind="tertiary"
											size="sm"
											onClick={openSupport}
										>
											<span>{t("support")}</span>
											<MoveRight className="size-5" />
										</Button>
									)}
								</div>
							</>
						)
					: (
							<>
								<p>{t("forgot_password_description")}</p>
								<FormField name="email">
									{(field) => (
										<>
											<InputLabel>{t("email_address")}</InputLabel>
											<InputText
												{...field.props}
												autoComplete="email"
												type="email"
											/>
										</>
									)}
								</FormField>
								<div className="flex flex-col gap-4">
									<div className="flex gap-2 desktop:flex-row-reverse">
										<FormButton className="min-w-44" size="sm" />
										<ButtonLink
											className="flex w-fit flex-row gap-2 opacity-75 desktop:flex-row-reverse"
											href={urls.login()}
											kind="tertiary"
											size="sm"
										>
											<span>{t("or_log_in")}</span>
											<MoveRight className="size-5 desktop:rotate-180" />
										</ButtonLink>
									</div>
									<FormInputMessages
										messages={errors.map((value) => ({ type: "error", value }))}
									/>
								</div>
							</>
						)}
		</Form>
	);
};
