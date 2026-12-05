/* eslint-disable react-refresh/only-export-components */
import { Geolocation } from "@capacitor/geolocation";
import { useCallback } from "react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";

import { isApiError } from "~/api-client";
import { Button } from "~/components/button";
import { updateProfileGeolocation } from "~/generated/api/sdk.gen";
import { useDevice } from "~/hooks/use-device";
import { profileChanged, useOwnProfile } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useMutation } from "~/query";

async function setGeolocation(userId: string, coordinates: { longitude: number; latitude: number } | null) {
	await updateProfileGeolocation({
		path: { user_id: userId },
		body: coordinates ?? { longitude: null, latitude: null }
	});
	await profileChanged(userId);
}

async function captureGeolocation(userId: string, native: boolean) {
	if (native)
		await Geolocation.requestPermissions({ permissions: ["coarseLocation"] });

	const { coords: { longitude, latitude } } = await Geolocation.getCurrentPosition();
	await setGeolocation(userId, { longitude, latitude });
}

// The message for a failed location change, in the person's language where there is one.
export function useGeolocationError() {
	const { t } = useTranslation();
	const toasts = useToast();

	return useCallback((reason: unknown) => {
		if (isApiError(reason)) {
			const [{ code, message } = { code: "", message: "" }] = reason.errors;
			return toasts.addError(t(`errors.${code}` as any, { defaultValue: message }));
		}

		toasts.addError(reason as Error);
	}, [t, toasts]);
}

export function useApplyGeolocation() {
	const { user } = useSession();
	const { native } = useDevice();
	const { longitude, latitude } = useOwnProfile(user.id);

	const hasLocation = longitude !== null && latitude !== null;

	return useCallback(
		async (enabled: boolean) => {
			if (enabled) return captureGeolocation(user.id, native);
			if (hasLocation) await setGeolocation(user.id, null);
		},
		[native, user.id, hasLocation]
	);
}

export const InputGeolocation: FC = () => {
	const { t } = useTranslation();
	const toasts = useToast();
	const { user } = useSession();
	const { native } = useDevice();
	const { longitude, latitude } = useOwnProfile(user.id);
	const geolocationError = useGeolocationError();

	const hasLocation = longitude !== null && latitude !== null;

	const { isPending, mutate } = useMutation({
		mutationFn: () => captureGeolocation(user.id, native),
		onSuccess: () => toasts.add(t("geolocation_updated")),
		onError: geolocationError
	});

	return (
		<div className="flex gap-2">
			<Button
				pending={isPending}
				size="sm"
				onClick={() => mutate()}
			>
				{isPending
					? t("updating")
					: hasLocation
						? t("update_location")
						: t("enable")}
			</Button>

			{hasLocation && (
				<Button
					kind="tertiary"
					size="sm"
					onClick={() => {
						setGeolocation(user.id, null)
							.then(() => toasts.add(t("geolocation_removed")))
							.catch(geolocationError);
					}}
				>
					{t("remove")}
				</Button>
			)}
		</div>
	);
};
