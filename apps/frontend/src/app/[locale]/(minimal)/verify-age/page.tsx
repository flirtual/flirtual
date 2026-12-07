import { skipToken, useQuery } from "@tanstack/react-query";
import { AlertCircle } from "lucide-react";
import { useCallback, useEffect, useState } from "react";
import { Trans, useTranslation } from "react-i18next";
import invariant from "tiny-invariant";

import { getAgeVerification, startAgeVerification } from "@flirtual/api-client";
import type { StartAgeVerificationData } from "@flirtual/api-client";
import { Button, ButtonLink } from "~/components/button";
import { InlineLink } from "~/components/inline-link";
import { ModelCard } from "~/components/model-card";
import { useDevice } from "~/hooks/use-device";
import { useOptionalSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { i18n, useLocale } from "~/i18n";
import { isLocale } from "~/i18n/languages";
import { metaMerge, rootMeta } from "~/meta";
import { invalidate, queryClient, sessionKey } from "~/query";
import { throwRedirect } from "~/redirect";
import { urls } from "~/urls";

import type { Route } from "./+types/page";

type AgeVerificationMethods = NonNullable<NonNullable<StartAgeVerificationData["body"]>["methods"]>;

// The latest check, or null before the first.
async function currentAgeVerification(userId: string) {
	const { data, error, response } = await getAgeVerification({ path: { user_id: userId }, throwOnError: false });
	if (response?.status === 404) return null;
	if (error) throw error;
	return data;
}

// Yoti's pages, in the language of ours.
function localized(url: string, locale: string) {
	const localizedUrl = new URL(url);
	localizedUrl.searchParams.set("locale", locale);
	return localizedUrl.toString();
}

export const meta: Route.MetaFunction = (options) => {
	invariant(isLocale(options.params.locale));
	const t = i18n.getFixedT(options.params.locale);

	return metaMerge([
		...rootMeta(options),
		{ title: t("page_title", { name: t("verify_age_title") }) }
	]);
};

export default function VerifyAgePage() {
	const { t } = useTranslation();
	const [locale] = useLocale();
	const { native } = useDevice();
	const { addError } = useToast();

	const session = useOptionalSession();
	const [pending, setPending] = useState<AgeVerificationMethods | null>(null);

	const userId = session?.user.id;

	const start = useCallback(async (methods: AgeVerificationMethods) => {
		if (!userId) return;
		setPending(methods);

		try {
			const { data: { url } } = await startAgeVerification({ path: { user_id: userId }, body: { methods } });
			if (!url) return;

			if (native) window.open(localized(url, locale), "_blank");
			else window.location.href = localized(url, locale);
		}
		catch (reason) {
			await addError(reason);
		}

		setPending(null);
	}, [userId, locale, native, addError]);

	const required = !!session?.user.ban?.verification_required;

	const { data: verification } = useQuery({
		queryKey: ["age-verification", userId],
		queryFn: userId ? () => currentAgeVerification(userId) : skipToken,
		refetchInterval: ({ state: { data } }) =>
			required && data?.status !== "fail" ? 5000 : false
	}, queryClient);

	const status = verification?.status;
	const verified = status === "complete";

	useEffect(() => {
		if (!verified) return;
		void invalidate({ queryKey: sessionKey() });
	}, [verified]);

	if (!session) throwRedirect(urls.login(urls.verifyAge));

	if (!required && verification === undefined) return null;

	if (!required && !verified)
		throwRedirect(session.user.ban
			? urls.banned
			: session.user.status === "registered"
				? urls.onboarding(1)
				: urls.discover("dates"));

	if (!required && verified) {
		return (
			<ModelCard branded miniFooter title={t("verify_age_verified_title")}>
				<div className="flex flex-col gap-6">
					<p>{t("verify_age_verified_description")}</p>
					<ButtonLink href={urls.default}>{t("continue")}</ButtonLink>
				</div>
			</ModelCard>
		);
	}

	return (
		<ModelCard branded miniFooter title={t("verify_age_title")}>
			<div className="flex flex-col gap-6">
				<p>{t("verify_age_description")}</p>
				<p>
					<Trans
						components={{ yotiPrivacyLink: <InlineLink href={urls.resources.yotiPrivacy} /> }}
						i18nKey="verify_age_privacy"
					/>
				</p>
				{(status === "fail" || status === "error") && (
					<div className="flex gap-2 font-nunito text-lg text-red-600 dark:text-red-400">
						<AlertCircle className="mt-0.5 size-6 shrink-0" />
						<span>
							{t(status === "fail" ? "verify_age_failed" : "verify_age_errored")}
						</span>
					</div>
				)}
				<div className="flex flex-col gap-4">
					<Button
						disabled={!!pending}
						pending={pending === "recommended"}
						onClick={() => void start("recommended")}
					>
						{t("verify_age_start")}
					</Button>
					<Button
						disabled={!!pending}
						kind="secondary"
						pending={pending === "alternative"}
						onClick={() => void start("alternative")}
					>
						{t("verify_age_more_options")}
					</Button>
				</div>
			</div>
		</ModelCard>
	);
}
