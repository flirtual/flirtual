import type { ParseKeys } from "i18next";
import type { FC } from "react";
import { useTranslation } from "react-i18next";

interface SensitiveTextProps {
	i18nKey: ParseKeys;
	sensitive: Record<string, string | null | undefined>;
	values?: Record<string, string>;
}

export const SensitiveText: FC<SensitiveTextProps> = ({ i18nKey, sensitive, values }) => {
	const { t } = useTranslation();
	const marked = Object.fromEntries(Object.entries(sensitive).map(([key, value]) => [key, `\uE000${value ?? ""}\uE001`]));

	return String(t(i18nKey, { ...values, ...marked } as never))
		.split(/\uE000([^\uE001]*)\uE001/)
		.map((text, index) => (index % 2 === 1
			? <span key={index} data-sensitive>{text}</span>
			: text));
};
