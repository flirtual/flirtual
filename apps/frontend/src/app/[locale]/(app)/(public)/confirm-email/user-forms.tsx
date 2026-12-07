import { useMutation } from "@tanstack/react-query";
import ms from "ms" with { type: "macro" };
import { Trans, useTranslation } from "react-i18next";

import { sendEmailConfirmationMutation, updateUserEmailMutation } from "@flirtual/api-client/react-query";
import { CopyClick } from "~/components/copy-click";
import { Form, FormButton } from "~/components/forms";
import { InputLabel, InputText } from "~/components/inputs";
import { useInterval } from "~/hooks/use-interval";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { invalidate, sessionKey } from "~/query";

export const UserForms: React.FC = () => {
	const { user } = useSession();

	const toasts = useToast();
	const { t } = useTranslation();
	const { mutateAsync: updateEmail } = useMutation(updateUserEmailMutation());
	const { mutateAsync: sendEmailConfirmation } = useMutation(sendEmailConfirmationMutation());

	useInterval(() => invalidate({ queryKey: sessionKey() }), ms("1s"));

	// Meta sign-in provides no email; collect one before it can be confirmed.
	if (!user.email) {
		return (
			<Form
				className="flex flex-col gap-4"
				fields={{ email: "" }}
				requireChange={["email"]}
				onSubmit={async (body) => {
					await updateEmail({ path: { user_id: user.id }, body });
					toasts.add(t("confirmation_email_resent"));

					await invalidate({ queryKey: sessionKey() });
				}}
			>
				{({ FormField }) => (
					<div className="flex flex-col gap-4">
						<div className="flex flex-col gap-2">
							<h1 className="font-montserrat text-xl font-semibold">
								{t("one_more_step")}
							</h1>
							<span className="text-lg">{t("add_confirm_email")}</span>
						</div>
						<FormField name="email">
							{(field) => (
								<>
									<InputLabel {...field.labelProps}>
										{t("email_address")}
									</InputLabel>
									<InputText {...field.props} autoComplete="email" type="email" />
								</>
							)}
						</FormField>
						<FormButton>{t("continue")}</FormButton>
					</div>
				)}
			</Form>
		);
	}

	return (
		<>
			<Form
				className="flex flex-col gap-4"
				fields={{}}
				requireChange={false}
				onSubmit={async () => {
					await sendEmailConfirmation({});
					toasts.add(t("confirmation_email_resent"));

					await invalidate({ queryKey: sessionKey() });
				}}
			>
				<div className="flex flex-col gap-2">
					<h1 className="font-montserrat text-xl font-semibold">
						{t("one_more_step")}
					</h1>
					<span className="text-lg">
						<Trans
							components={{
								copy: <CopyClick data-mask className="font-semibold select-all" value={user.email} />,
							}}
							i18nKey="confirm_email_check_inbox"
							values={{ email: user.email }}
						/>
					</span>
				</div>
				<FormButton>{t("send_again")}</FormButton>
			</Form>
			<Form
				fields={{
					email: user.email,
					email_confirmation: "",
					current_password: ""
				}}
				className="mt-8"
				requireChange={["email", "email_confirmation", "current_password"]}
				onSubmit={async (body) => {
					await updateEmail({ path: { user_id: user.id }, body });
					toasts.add(t("email_changed"));

					await invalidate({ queryKey: sessionKey() });
				}}
			>
				{({ FormField }) => (
					<div className="flex flex-col gap-4">
						<div>
							<h1 className="font-montserrat text-xl font-semibold">
								{t("confirm_email_wrong_address")}
							</h1>
							<h2 className="text-lg">
								{t("confirm_email_change_address")}
							</h2>
						</div>
						<FormField name="email">
							{(field) => (
								<>
									<InputLabel {...field.labelProps}>
										{t("new_email_address")}
									</InputLabel>
									<InputText
										{...field.props}
										autoComplete="email"
										type="email"
									/>
								</>
							)}
						</FormField>
						<FormField name="email_confirmation">
							{(field) => (
								<>
									<InputLabel {...field.labelProps}>
										{t("confirm_email_address")}
									</InputLabel>
									<InputText {...field.props} autoComplete="off" type="email" />
								</>
							)}
						</FormField>
						<FormField name="current_password">
							{(field) => (
								<>
									<InputLabel {...field.labelProps}>
										{t("confirm_current_password")}
									</InputLabel>
									<InputText
										{...field.props}
										autoComplete="current-password"
										type="password"
									/>
								</>
							)}
						</FormField>
						<FormButton>{t("update_email")}</FormButton>
					</div>
				)}
			</Form>
		</>
	);
};
