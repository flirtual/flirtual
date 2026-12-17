import { Plus } from "lucide-react";
import { useEffect, useState } from "react";
import { useTranslation } from "react-i18next";

import { addPasskey, apiErrorCode, passkeyRegistrationOptions } from "@flirtual/api-client";
import { Button } from "~/components/button";
import { useDevice } from "~/hooks/use-device";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { creationOptions, registration } from "~/passkeys";
import { invalidate, queryClient, sessionFetcher, sessionKey, useMutation, useQuery } from "~/query";

import { PasskeyButton } from "./passkey-button";

interface AAGUUIDInfo {
	name: string;
	icon_dark: string;
	icon_light: string;
}

interface AAGUIDData {
	[key: string]: AAGUUIDInfo;
}

function useAaguid() {
	return useQuery({
		queryKey: ["aaguid"],
		queryFn: async () => {
			const response = await fetch("https://raw.githubusercontent.com/passkeydeveloper/passkey-authenticator-aaguids/main/combined_aaguid.json");
			return (await response.json()) as AAGUIDData;
		},
		placeholderData: {} as AAGUIDData
	});
}

export const PasswordPasskeyForm: React.FC<{ heading: boolean }> = ({ heading }) => {
	const session = useSession();
	const { native, android } = useDevice();
	const toasts = useToast();
	const { t } = useTranslation();

	const [passkeysAvailable, setPasskeysAvailable] = useState(false);
	const aaguidData = useAaguid();

	useEffect(() => {
		if (
			session
			&& window.PublicKeyCredential
			&& PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable
			&& PublicKeyCredential.isConditionalMediationAvailable
		) {
			void Promise.all([
				PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable(),
				PublicKeyCredential.isConditionalMediationAvailable()
			]).then((results) => {
				return setPasskeysAvailable(results.every((r) => r === true));
			});
		}
	}, [session]);

	const { mutate, isPending } = useMutation({
		mutationKey: sessionKey(),
		mutationFn: async () => {
			const { data: { challenge, options } } = await passkeyRegistrationOptions({ path: { user_id: session.user.id } });

			const credential = (await navigator.credentials
				.create({ publicKey: creationOptions(options) })
				.catch((reason) => {
					if (reason instanceof Error && reason.name === "InvalidStateError") {
						return toasts.add({
							type: "warning",
							value: t("passkey_already_added")
						});
					}
					toasts.addError(reason);
				})) as PublicKeyCredential;

			if (!credential) return;

			const passkeys = new Set(session.user.passkeys?.map(({ id }) => id));

			await addPasskey({ path: { user_id: session.user.id }, body: { challenge, ...registration(credential) } })
				.catch(async (reason) => {
					if (apiErrorCode(reason) !== "request_completed") throw reason;

					// Its response was lost, so check whether it was added.
					const current = await queryClient.fetchQuery({ queryKey: sessionKey(), queryFn: sessionFetcher });
					if (!current?.user.passkeys?.some(({ id }) => !passkeys.has(id)))
						throw new Error(t("errors.passkey_registration_failed"));
				});
			await invalidate({ queryKey: sessionKey() });
		},
		onError: toasts.addError
	});

	return (
		<>
			<div className="flex flex-col gap-4">
				{heading && <span className="text-2xl font-semibold">{t("passkeys")}</span>}
				<span className="text-black-50 dark:text-white-50 vision:text-white-50">
					{t("passkeys_description")}
				</span>
				{native && android && (
					<span className="text-black-50 dark:text-white-50">
						⚠️
						{" "}
						{t("passkeys_android_unsupported")}
					</span>
				)}
			</div>
			{session.user.passkeys && session.user.passkeys.length > 0 && (
				<div className="flex flex-col gap-4">
					{session.user.passkeys.map((passkey) => (
						<PasskeyButton
							id={passkey.id}
							key={passkey.id}
							name={aaguidData[passkey.aaguid]?.name}
							date={new Date(passkey.created_at)}
							icon={aaguidData[passkey.aaguid]?.icon_dark}
						/>
					))}
				</div>
			)}

			<Button
				{...(!passkeysAvailable && { disabled: true })}
				Icon={Plus}
				pending={isPending}
				type="button"
				onClick={() => mutate()}
			>
				<span>
					{t("add_passkey")}
					{!passkeysAvailable && (
						<span className="sentence-space">
							{native ? t("unsupported_device") : t("unsupported_browser")}
						</span>
					)}
				</span>
			</Button>
		</>
	);
};
