import { useMutation } from "@tanstack/react-query";
import { useTranslation } from "react-i18next";

import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import { InputLabel, InputText } from "~/components/inputs";
import { updateUserEmailMutation } from "~/generated/api/@tanstack/react-query.gen";
import { useSession } from "~/hooks/use-session";
import { useNavigate } from "~/i18n";
import { invalidate, sessionKey } from "~/query";
import { urls } from "~/urls";

export const EmailForm: React.FC = () => {
	const { t } = useTranslation();
	const navigate = useNavigate();

	const { user } = useSession();
	const hasPassword = user.hasPassword === true;
	const { mutateAsync: updateEmail } = useMutation(updateUserEmailMutation());

	return (
		<Form
			fields={{
				email: user.email ?? "",
				email_confirmation: "",
				...(hasPassword ? { current_password: "" } : {})
			}}
			className="flex flex-col gap-8"
			onSubmit={async (body) => {
				await updateEmail({ path: { id: user.id }, body });
				await invalidate({ queryKey: sessionKey() });

				navigate(urls.confirmEmail({ to: urls.settings.list() }));
			}}
		>
			{({ FormField }) => (
				<>
					<FormField name="email">
						{(field) => (
							<>
								<InputLabel>{t("new_email_address")}</InputLabel>
								<InputText {...field.props} type="email" />
							</>
						)}
					</FormField>
					<FormField name="email_confirmation">
						{(field) => (
							<>
								<InputLabel>{t("confirm_new_email_address")}</InputLabel>
								<InputText {...field.props} type="email" />
							</>
						)}
					</FormField>
					{hasPassword && (
						<FormField name="current_password">
							{(field) => (
								<>
									<InputLabel>{t("confirm_current_password")}</InputLabel>
									<InputText
										{...field.props}
										autoComplete="current-password"
										type="password"
									/>
								</>
							)}
						</FormField>
					)}
					<FormButton>{t("update")}</FormButton>
				</>
			)}
		</Form>
	);
};
