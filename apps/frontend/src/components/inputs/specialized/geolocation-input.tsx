/* eslint-disable react-refresh/only-export-components */
import { Geolocation } from "@capacitor/geolocation";
import type { TFunction } from "i18next";
import { useCallback } from "react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";

import { updateProfileGeolocation } from "@flirtual/api-client";
import { isPluginUnsupported } from "~/capacitor";
import { Button } from "~/components/button";
import { ExpectedError } from "~/expected-error";
import { useDevice } from "~/hooks/use-device";
import { profileChanged, useOwnProfile } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useMutation } from "~/query";

async function setGeolocation(userId: string, coordinates: { longitude: number; latitude: number } | null) {
	await updateProfileGeolocation({
		path: { profile_id: userId },
		body: coordinates ?? { longitude: null, latitude: null }
	});
	await profileChanged(userId);
}

// https://capacitorjs.com/docs/apis/geolocation#errors, and `GeolocationPositionError.code` on the web.
const permissionDeniedCodes: Array<unknown> = [1, "OS-PLUG-GLOC-0003", "OS-PLUG-GLOC-0008"];

// Location is switched off on the device, or the prompt to switch it on was declined.
const locationOffCodes: Array<unknown> = ["OS-PLUG-GLOC-0007", "OS-PLUG-GLOC-0009", "OS-PLUG-GLOC-0017"];

async function currentCoordinates(t: TFunction, native: boolean) {
	try {
		if (native)
			await Geolocation.requestPermissions({ permissions: ["coarseLocation"] });

		const { coords: { longitude, latitude } } = await Geolocation.getCurrentPosition({
			// A first fix indoors can take longer than the default 10 seconds, and matching needs
			// neither a fresh nor a precise one.
			timeout: 30_000,
			maximumAge: 10 * 60_000
		});
		return { longitude, latitude };
	}
	catch (reason) {
		// An app too old to have the plugin asks to be updated.
		if (isPluginUnsupported(reason)) throw reason;

		const { code } = reason as { code?: unknown };

		const denied = permissionDeniedCodes.includes(code);
		const GeolocationError = denied || locationOffCodes.includes(code) ? ExpectedError : Error;

		throw new GeolocationError(t(
			denied
				? "errors.geolocation_permission_denied"
				: code === "UNAVAILABLE"
					? "errors.geolocation_not_supported"
					: "errors.geolocation_failed"
		), { cause: reason });
	}
}

async function captureGeolocation(t: TFunction, userId: string, native: boolean) {
	await setGeolocation(userId, await currentCoordinates(t, native));
}

export function useApplyGeolocation() {
	const { t } = useTranslation();
	const { user } = useSession();
	const { native } = useDevice();
	const { longitude, latitude } = useOwnProfile(user.id);

	const hasLocation = longitude !== null && latitude !== null;

	return useCallback(
		async (enabled: boolean) => {
			if (enabled) return captureGeolocation(t, user.id, native);
			if (hasLocation) await setGeolocation(user.id, null);
		},
		[t, native, user.id, hasLocation]
	);
}

export const InputGeolocation: FC = () => {
	const { t } = useTranslation();
	const toasts = useToast();
	const { user } = useSession();
	const { native } = useDevice();
	const { longitude, latitude } = useOwnProfile(user.id);

	const hasLocation = longitude !== null && latitude !== null;

	const { isPending, mutate } = useMutation({
		mutationFn: () => captureGeolocation(t, user.id, native),
		onSuccess: () => toasts.add(t("geolocation_updated")),
		onError: toasts.addError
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
							.catch(toasts.addError);
					}}
				>
					{t("remove")}
				</Button>
			)}
		</div>
	);
};
