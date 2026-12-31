import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";

import { ButtonLink } from "~/components/button";
import { useHydrated } from "~/hooks/use-hydrated";
import { useOptionalSession } from "~/hooks/use-session";
import { urls } from "~/urls";

import { SignUpButton } from "./sign-up-button";
import { SqueakyFlitty } from "./squeaky-flitty";

export const CallToActionGuest: FC<{ className?: string }> = ({ className }) => {
	const { t } = useTranslation();

	return (
		<div className={twMerge("grid grid-cols-2 gap-2", className)}>
			<SignUpButton tabIndex={1} />
			<ButtonLink href={urls.login()} kind="secondary" tabIndex={2}>
				{t("log_in")}
			</ButtonLink>
		</div>
	);
};

export const CallToAction: FC<{ className?: string }> = ({ className }) => {
	const { t } = useTranslation();
	const session = useOptionalSession();
	// Often here before the page hydrates, and this page was prerendered for a guest.
	const hydrated = useHydrated();

	if (session && hydrated) return (
		<div className={twMerge("gap-2", className)}>
			<SqueakyFlitty>
				<ButtonLink className="isolate" href={urls.discover("dates")}>
					{t("start_matching")}
				</ButtonLink>
			</SqueakyFlitty>
		</div>
	);

	return <CallToActionGuest className={className} />;
};
