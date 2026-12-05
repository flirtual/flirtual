import { useSuspenseQuery } from "@tanstack/react-query";

import { listPlansOptions } from "~/generated/api/@tanstack/react-query.gen";
import { useLocale } from "~/i18n";

export const plansOptions = (locale: string) => listPlansOptions({ query: { locale } });

export function usePlans() {
	const [locale] = useLocale();
	return useSuspenseQuery(plansOptions(locale)).data;
}
