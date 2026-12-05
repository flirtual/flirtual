import { useSuspenseQuery } from "@tanstack/react-query";

import { listPlansOptions } from "@flirtual/api-client/react-query";
import { useLocale } from "~/i18n";

export const plansOptions = (locale: string) => listPlansOptions({ query: { locale } });

export function usePlans() {
	const [locale] = useLocale();
	return useSuspenseQuery(plansOptions(locale)).data;
}
