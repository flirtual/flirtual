import type { FC, PropsWithChildren } from "react";
import { Trans, useTranslation } from "react-i18next";
import invariant from "tiny-invariant";

import * as brand from "~/brand";
import { InlineButton } from "~/components/inline-button";
import { InlineLink } from "~/components/inline-link";
import { ModelCard } from "~/components/model-card";
import { useSupport } from "~/hooks/use-support";
import { i18n } from "~/i18n";
import { isLocale } from "~/i18n/languages";
import { metaMerge, rootMeta } from "~/meta";
import { urls } from "~/urls";

import type { Route } from "./+types/page";

export const meta: Route.MetaFunction = (options) => {
	invariant(isLocale(options.params.locale));
	const t = i18n.getFixedT(options.params.locale);

	return metaMerge([
		...rootMeta(options),
		{ title: t("page_title", { name: t("community_guidelines") }) },
		{ name: "description", content: t("guidelines_meta_description") }
	]);
};

const ReportLink: FC<PropsWithChildren> = ({ children }) => {
	const { t } = useTranslation();
	const { available, openSupport } = useSupport({
		title: t("make_a_report"),
		confirmation: t("report_submitted"),
		knowledgeBase: false,
		group: "moderation"
	});

	if (!available) return <InlineLink href={urls.resources.contactDirect}>{children}</InlineLink>;
	return <InlineButton onClick={openSupport}>{children}</InlineButton>;
};

export default function GuidelinesPage() {
	const { t } = useTranslation();

	return (
		<ModelCard className="w-full desktop:max-w-2xl" title={t("community_guidelines")}>
			<div className="flex flex-col gap-8">
				<Trans
					components={{
						p: <p className="select-text [p+&]:mt-2" />,
						section: <section className="flex flex-col gap-4 select-children" />,
						group: <div className="flex flex-col gap-1" />,
						h1: <h1 className="text-2xl font-semibold" />,
						h2: <h2 className="text-xl font-semibold" />,
						h3: <h3 className="font-semibold" />,
						hr: <hr className="h-px w-full border-0 bg-white-40 dark:bg-black-60 vision:bg-transparent" />,
						"safety-email": <InlineLink href={urls.resources.safetyEmail} />,
						vulnerability: <InlineLink href={urls.resources.vulnerabilityReport} />,
						email: <InlineLink href={urls.resources.contactDirect} />,
						report: <ReportLink />,
						"mental-health": <InlineLink href={urls.guides.mentalHealth} />,
						nsfw: <InlineLink href={urls.settings.nsfw} />,
						terms: <InlineLink href={urls.resources.termsOfService} />,
						privacy: <InlineLink href={urls.resources.privacyPolicy} />
					}}
					i18nKey="guidelines_body"
					values={{ safety_email: brand.safetyEmail }}
				/>
			</div>
		</ModelCard>
	);
}
