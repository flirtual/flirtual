import { useMutation, useSuspenseQuery } from "@tanstack/react-query";
import { AndroidSettings, IOSSettings, NativeSettings } from "capacitor-native-settings";
import { Mail, Smartphone } from "lucide-react";
import { Trans, useTranslation } from "react-i18next";
import { fromEntries } from "remeda";

import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import { InlineButton } from "~/components/inline-button";
import { InputLabelHint } from "~/components/inputs";
import { InputCheckboxList } from "~/components/inputs/checkbox-list";
import { Tooltip, TooltipContent, TooltipTrigger } from "~/components/tooltip";
import {
	getEmailNotificationsOptions,
	getEmailNotificationsQueryKey,
	getPushNotificationsOptions,
	getPushNotificationsQueryKey,
	updateEmailNotificationsMutation,
	updatePushNotificationsMutation
} from "~/generated/api/@tanstack/react-query.gen";
import { useDevice } from "~/hooks/use-device";
import { requestNotificationPermission, useNotifications } from "~/hooks/use-notifications";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { invalidate, mutate, sessionKey } from "~/query";

const notifications = ["matches", "messages", "likes", "reminders", "newsletter"] as const;

function openNotificationSettings() {
	return NativeSettings.open({
		optionAndroid: AndroidSettings.AppNotification,
		optionIOS: IOSSettings.App
	});
}

export const NotificationsForm: React.FC = () => {
	const { user } = useSession();
	const toasts = useToast();
	const { native } = useDevice();
	const { status } = useNotifications();
	const { t } = useTranslation();

	const path = { preferences_id: user.id };
	const { data: email } = useSuspenseQuery(getEmailNotificationsOptions({ path }));
	const { data: push } = useSuspenseQuery(getPushNotificationsOptions({ path }));
	const { mutateAsync: updateEmail } = useMutation(updateEmailNotificationsMutation());
	const { mutateAsync: updatePush } = useMutation(updatePushNotificationsMutation());

	return (
		<Form
			fields={{
				email: notifications.filter((key) => email[key]),
				push: notifications.filter((key) => push[key])
			}}
			className="flex flex-col gap-8"
			onSubmit={async (values) => {
				const [newEmail, newPush] = await Promise.all([
					updateEmail({ path, body: fromEntries(notifications.map((key) => [key, values.email.includes(key)])) }),
					updatePush({ path, body: fromEntries(notifications.map((key) => [key, values.push.includes(key)])) })
				]);

				if (values.push.length > 0 && native)
					await requestNotificationPermission();

				await Promise.all([
					mutate(getEmailNotificationsQueryKey({ path }), newEmail),
					mutate(getPushNotificationsQueryKey({ path }), newPush),
					invalidate({ queryKey: sessionKey() })
				]);
				await toasts.add(t("saved_notifications"));
			}}
		>
			{({ FormField, fields }) => (
				<>
					<div className="grid grid-cols-[1fr_auto_auto] gap-4">
						<div />
						<Tooltip>
							<TooltipTrigger asChild>
								<Mail width="32" />
							</TooltipTrigger>
							<TooltipContent>{t("emails")}</TooltipContent>
						</Tooltip>
						<Tooltip>
							<TooltipTrigger asChild>
								<Smartphone width="32" />
							</TooltipTrigger>
							<TooltipContent>{t("mobile_notifications")}</TooltipContent>
						</Tooltip>

						<div className="flex flex-col gap-2">
							{([
								"match_notifications",
								"message_notifications",
								"weekly_likes_summary",
								"tips_and_reminders",
								"product_updates"
							] as const).map((type) => (
								<span
									key={type}
									className="flex h-8 items-center text-lg leading-4"
								>
									{t(type)}
								</span>
							))}
						</div>

						<FormField name="email">
							{(field) => (
								<InputCheckboxList
									{...field.props}
									items={[
										{ key: "matches", label: null },
										{ key: "messages", label: null },
										{ key: "likes", label: null },
										{ key: "reminders", label: null },
										{ key: "newsletter", label: null }
									]}
								/>
							)}
						</FormField>
						<FormField name="push">
							{(field) => (
								<InputCheckboxList
									{...field.props}
									items={[
										{ key: "matches", label: null },
										{ key: "messages", label: null },
										{ key: "likes", label: null },
										{ key: "reminders", label: null },
										{ key: "newsletter", label: null }
									]}
								/>
							)}
						</FormField>
					</div>
					{native
						&& status === "denied"
						&& fields.push.props.value.length > 0 && (
						<InputLabelHint>
							<Trans
								components={{
									settings: (
										<InlineButton
											className="underline"
											highlight={false}
											onClick={openNotificationSettings}
										/>
									)
								}}
								i18nKey="push_notifications_blocked"
							/>
						</InputLabelHint>
					)}
					<FormButton>{t("update")}</FormButton>
				</>
			)}
		</Form>
	);
};
