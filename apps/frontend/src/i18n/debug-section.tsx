import type { FC } from "react";

import { Rows, Section, Select } from "~/components/debug/fields";

import {
	defaultLocale,
	localeNames,
	locales,
	setTranslationPreview,
	useLocale,
	useTranslationPreview
} from ".";
import type { Locale, TranslationPreview } from ".";
import { allLocales } from "./languages";

export const LanguageDebugSection: FC = () => {
	const [locale, setLocale] = useLocale();
	const preview = useTranslationPreview();

	return (
		<Section changed={locale !== defaultLocale || !!preview} title="Language">
			<Rows>
				<Select changed={locale !== defaultLocale} label="Language" value={locale} onChange={({ target }) => void setLocale(target.value as Locale)}>
					{locales.map((locale) => <option key={locale} value={locale}>{localeNames[locale]}</option>)}
				</Select>
				<Select
					changed={!!preview}
					label="Preview text"
					value={preview ?? ""}
					onChange={({ target }) => void setTranslationPreview((target.value || null) as TranslationPreview | null)}
				>
					<option value="">Off</option>
					<option value="keys">Message keys</option>
					{allLocales.map((locale) => <option key={locale} value={locale}>{localeNames[locale]}</option>)}
				</Select>
			</Rows>
		</Section>
	);
};
