import { useTranslation } from "react-i18next";
import invariant from "tiny-invariant";

import { ModelCard } from "~/components/model-card";
import { vrTags } from "~/features";
import { i18n } from "~/i18n";
import { isLocale } from "~/i18n/languages";
import { metaMerge, rootMeta } from "~/meta";

import { resolveLoginConnection } from "../login/last-connection";
import type { Route } from "./+types/page";
import { SignUpForm } from "./form";

export async function clientLoader({ request }: Route.ClientLoaderArgs) {
	await resolveLoginConnection(request);
}

clientLoader.hydrate = true as const;

export const meta: Route.MetaFunction = (options) => {
	invariant(isLocale(options.params.locale));
	const t = i18n.getFixedT(options.params.locale);

	return metaMerge([
		...rootMeta(options),
		{ title: t("page_title", { name: t("create_account") }) },
		...(vrTags ? [{ name: "description", content: t("sign_up_meta_description") }] : [])
	]);
};

export default function Onboarding0Page() {
	const { t } = useTranslation();

	return (
		<ModelCard
			branded
			brandedLink
			miniFooter
			className="shrink-0 desktop:max-w-xl"
			title={t("create_account")}
		>
			<SignUpForm />
		</ModelCard>
	);
}
