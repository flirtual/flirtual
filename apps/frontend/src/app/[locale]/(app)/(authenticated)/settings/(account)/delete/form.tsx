import { InAppReview } from "@capacitor-community/in-app-review";
import { useSuspenseQuery } from "@tanstack/react-query";
import type { FC } from "react";
import { Trans, useTranslation } from "react-i18next";

import { deleteAccount } from "~/api/delete-account";
import { activeEntitlements } from "~/api/user";
import { Form } from "~/components/forms";
import { FormAlternativeActionLink } from "~/components/forms/alt-action-link";
import { FormButton } from "~/components/forms/button";
import { InlineLink } from "~/components/inline-link";
import { InputLabel, InputSelect, InputText } from "~/components/inputs";
import { InputTextArea } from "~/components/inputs/textarea";
import { SupportButton } from "~/components/layout/support-button";
import { deleteReasonsOptions } from "~/data";
import { useDevice } from "~/hooks/use-device";
import { useSession } from "~/hooks/use-session";
import { useSupport } from "~/hooks/use-support";
import { useToast } from "~/hooks/use-toast";
import { useLocale } from "~/i18n";
import { invalidate, sessionKey } from "~/query";
import { urls } from "~/urls";

export const DeleteForm: FC = () => {
	const { native } = useDevice();
	const { t } = useTranslation();
	const support = useSupport();
	const toasts = useToast();
	const [locale] = useLocale();
	const { data: deleteReasons } = useSuspenseQuery(deleteReasonsOptions({ locale }));

	const { user } = useSession();
	const hasPassword = user.has_password === true;

	const entitlements = activeEntitlements(user);
	const lifetime = entitlements.find((entitlement) => entitlement.kind === "one_time");

	const appleSubscription = entitlements.find(
		(entitlement) =>
			entitlement.kind === "subscription" && entitlement.store === "app_store"
	);

	const otherSubscription = entitlements.find(
		(entitlement) =>
			entitlement.kind === "subscription" && entitlement.store !== "app_store"
	);

	return (
		<Form
			fields={{
				reason: "",
				comment: "",
				...(hasPassword ? { currentPassword: "" } : {})
			}}
			className="flex flex-col gap-8"
			onSubmit={async ({ currentPassword, ...body }) => {
				try {
					await deleteAccount({
						path: { user_id: user.id },
						body: { ...body, current_password: currentPassword }
					});
					toasts.add(t("deleted_account"));
				}
				finally {
					await invalidate({ queryKey: sessionKey() });
				}
			}}
		>
			{({ FormField, fields }) => (
				<>
					{entitlements.length > 0 && (
						<div className="rounded-lg bg-brand-gradient px-6 py-4">
							<span className="flex flex-col gap-4 font-montserrat text-white-10">
								{lifetime && (
									<span>
										⚠️
										{" "}
										{t("delete_lifetime_warning")}
									</span>
								)}
								{appleSubscription && (
									<span>
										⚠️
										{" "}
										{t("delete_subscription_warning")}
										<br />
										<br />
										<Trans
											components={{
												appStoreLink: (
													<InlineLink
														className="underline"
														href={urls.manageSubscription.app_store}
													/>
												)
											}}
											i18nKey="delete_subscription_apple"
										/>
									</span>
								)}
								{otherSubscription && (
									<span>{t("delete_subscription_cancel")}</span>
								)}
							</span>
						</div>
					)}
					<span>{t("delete_account_reason")}</span>
					<FormField name="reason">
						{(field) => (
							<>
								<InputLabel>{t("reason")}</InputLabel>
								<InputSelect
									{...field.props}
									options={deleteReasons.map(({ id, name }) => ({ id, name: name ?? id }))}
									placeholder={t("select_a_reason")}
									onChange={(value) => {
										field.props.onChange(value);
										if (value === "relationship_here" && native)
											void InAppReview.requestReview();
									}}
								/>
								{field.props.value === "taking_a_break"
									? (
											<p>
												<Trans
													components={{
														deactivateLink: <InlineLink href={urls.settings.deactivateAccount} />
													}}
													i18nKey="delete_account_take_break"
												/>
												{" "}
											</p>
										)
									: field.props.value === "technical_issues" && support.available
										? (
												<p>
													{t("need_help")}
													<span className="sentence-space">
														<SupportButton />
													</span>
												</p>
											)
										: null}
							</>
						)}
					</FormField>
					<FormField name="comment">
						{(field) => (
							<>
								<InputLabel>{t("comment")}</InputLabel>
								<InputTextArea
									{...field.props}
									placeholder={
										fields.reason.props.value === "relationship_here"
											? t("delete_account_success_story")
											: t("delete_account_comment")
									}
									maxLength={1000}
									rows={4}
								/>
							</>
						)}
					</FormField>
					{hasPassword && (
						<FormField name="currentPassword">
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
					<div className="flex flex-col gap-4">
						<span>
							<Trans i18nKey="delete_account_confirm" />
						</span>
					</div>
					<FormButton>{t("delete_account")}</FormButton>
					<FormAlternativeActionLink href={urls.settings.deactivateAccount}>
						{t("deactivate_account_instead")}
					</FormAlternativeActionLink>
				</>
			)}
		</Form>
	);
};
