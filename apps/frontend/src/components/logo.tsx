import { useCallback } from "react";
import type { ComponentProps, FC } from "react";
import { useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";

import LogoDark from "@flirtual/assets/logo-dark.svg";
import LogoLight from "@flirtual/assets/logo-light.svg";
import type { Theme } from "~/hooks/use-theme";
import { useNavigate } from "~/i18n";
import { urls } from "~/urls";

export const Logo: FC<{ theme?: Theme } & Omit<ComponentProps<"img">, "src">> = ({ className, theme, ...props }) => {
	const { t } = useTranslation();
	const navigate = useNavigate();

	const elementProps = {
		alt: t("flirtual_logo"),
		onContextMenu: useCallback((event: React.MouseEvent<HTMLImageElement>) => {
			event.preventDefault();
			navigate(urls.resources.branding);
		}, [navigate]),
		...props
	};

	if (theme)
		return (
			<img
				{...elementProps}
				src={{
					dark: LogoLight,
					light: LogoDark
				}[theme]}
				className={className}
			/>
		);

	return (
		<>
			<img
				{...elementProps}
				className={twMerge("dark:hidden", className)}
				src={LogoDark}
			/>
			<img
				{...elementProps}
				className={twMerge("hidden dark:block", className)}
				src={LogoLight}
			/>
		</>
	);
};
