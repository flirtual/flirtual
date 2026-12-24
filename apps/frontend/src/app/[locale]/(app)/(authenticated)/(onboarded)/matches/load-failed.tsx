import type { FC } from "react";
import { useTranslation } from "react-i18next";

import { Button } from "~/components/button";

export const LoadFailed: FC<{ title: string; onRetry: () => void }> = ({ title, onRetry }) => {
	const { t } = useTranslation();

	return (
		<div className="flex shrink-0 items-center justify-between gap-4 px-4 py-3" role="alert">
			<span className="min-w-0 text-pretty text-black-60 dark:text-white-40">{title}</span>
			<Button size="xs" onClick={onRetry}>{t("try_again")}</Button>
		</div>
	);
};
