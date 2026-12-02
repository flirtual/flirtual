import { EnvelopeIcon } from "@heroicons/react/24/solid";
import type { ReactNode } from "react";
import { useTranslation } from "react-i18next";

import type { SupportOptions } from "~/components/support/dialog";
import { useSupport } from "~/hooks/use-support";

import { InlineButton } from "../inline-button";
import { FooterListIconLink, FooterListLink } from "./footer";

export const FooterSupportLink: React.FC = () => {
	const { t } = useTranslation();
	const { available, openSupport } = useSupport();
	if (!available) return null;

	return (
		<FooterListLink label={t("support")} onClick={openSupport} />
	);
};

export const FooterIconSupportLink: React.FC = () => {
	const { available, openSupport } = useSupport();
	if (!available) return null;

	return (
		<FooterListIconLink
			className="-mx-0.5 size-6 desktop:size-8"
			Icon={EnvelopeIcon}
			onClick={openSupport}
		/>
	);
};

export const SupportButton: React.FC<{ className?: string; children?: ReactNode } & SupportOptions> = ({
	className,
	children,
	...options
}) => {
	const { t } = useTranslation();
	const { available, openSupport } = useSupport(options);
	if (!available) return null;

	return (
		<InlineButton
			className={className}
			onClick={openSupport}
		>
			{children || t("contact_us")}
		</InlineButton>
	);
};
