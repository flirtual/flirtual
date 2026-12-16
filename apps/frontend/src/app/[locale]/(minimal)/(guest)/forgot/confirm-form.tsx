import { AlertCircle } from "lucide-react";
import { Trans, useTranslation } from "react-i18next";

import { resetPassword } from "@flirtual/api-client";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import { InlineLink } from "~/components/inline-link";
import { InputLabel, InputText } from "~/components/inputs";
import { useNavigate } from "~/i18n";
import { invalidate, sessionKey } from "~/query";
import { urls } from "~/urls";

import { next } from "../login/form";

export const ConfirmPasswordResetForm: React.FC<{ token: string; email: string }> = ({ token, email }) => {
	const { t } = useTranslation();
	const navigate = useNavigate();

	return (
		<Form
			fields={{
				token,
				email,
				password: "",
				passwordConfirmation: ""
			}}
			className="flex flex-col gap-8"
			onSubmit={async ({ password, passwordConfirmation }) => {
				await resetPassword({ body: { token, password, password_confirmation: passwordConfirmation } });

				// Resetting signs the user in, so they go on as from a login.
				await invalidate({ refetchType: "none" });
				await invalidate({ queryKey: sessionKey() });
				await navigate(next());
			}}
		>
			{({ FormField, fields }) => (
				<>
					{fields.token.errors.length > 0 && (
						<div className="flex gap-2 font-nunito text-lg text-red-600 dark:text-red-400">
							<AlertCircle className="mt-0.5 size-6 shrink-0" />
							<span>
								<Trans
									components={{ forgot: <InlineLink className="underline" highlight={false} href={urls.forgotPassword} /> }}
									i18nKey="errors.reset_password_link_invalid"
								/>
							</span>
						</div>
					)}
					<FormField name="email">
						{(field) => (
							<>
								<InputLabel>{t("email")}</InputLabel>
								<InputText
									{...field.props}
									disabled
									autoComplete="off"
									type="email"
								/>
							</>
						)}
					</FormField>
					<FormField name="password">
						{(field) => (
							<>
								<InputLabel>{t("new_password")}</InputLabel>
								<InputText
									{...field.props}
									autoFocus
									autoComplete="new-password"
									type="password"
								/>
							</>
						)}
					</FormField>
					<FormField name="passwordConfirmation">
						{(field) => (
							<>
								<InputLabel>{t("confirm_new_password")}</InputLabel>
								<InputText
									{...field.props}
									autoFocus
									autoComplete="new-password"
									type="password"
								/>
							</>
						)}
					</FormField>
					<FormButton />
				</>
			)}
		</Form>
	);
};
