import { Sparkles } from "lucide-react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";

import type { Entitlement } from "@flirtual/api-client";
import { InlineLink } from "~/components/inline-link";
import { advancedFilters, personality, vrTags } from "~/features";
import { useDevice } from "~/hooks/use-device";
import { useEntitlements } from "~/hooks/use-entitlements";
import { useMountTime } from "~/hooks/use-mount-time";
import { usePlans } from "~/hooks/use-plans";
import { useUserCount } from "~/hooks/use-user";
import { useLocale } from "~/i18n";
import { intlLocale } from "~/i18n/languages";
import { urls } from "~/urls";

import { PlanList } from "./plan-list";
import {
	MatchSubscriptionPlatform,
	VisionMessage
} from "./platform-mismatch";
import { EntitlementButtons, RestorePurchasesButton } from "./subscription-buttons";
import { SuccessMessage } from "./success-message";

const EntitlementStatus: FC<{ entitlement: Entitlement }> = ({
	entitlement
}) => {
	const { t } = useTranslation();
	const now = useMountTime();

	if (entitlement.renewal_pending) return t("renewal_pending");

	if (!entitlement.active) {
		return entitlement.entitled_until
			? t("canceled_on_date", { date: new Date(entitlement.entitled_until) })
			: t("since_date", { date: new Date(entitlement.created_at) });
	}

	// One-time entitlements don't expire.
	if (!entitlement.entitled_until)
		return t("since_date", { date: new Date(entitlement.created_at) });

	const days = Math.max(
		0,
		Math.ceil(
			(new Date(entitlement.entitled_until).getTime() - now) / 86_400_000
		)
	);

	return t(entitlement.renews ? "renews_in_days" : "expires_in_days", {
		count: days
	});
};

export const SubscriptionForm: FC = () => {
	const [locale] = useLocale();
	const { t } = useTranslation();

	const userCount = useUserCount();
	const { native } = useDevice();
	const plans = usePlans();
	const planNames = new Map(plans.map((plan) => [plan.id, plan.name]));

	const entitlements = useEntitlements().filter(
		(entitlement) => entitlement.kind !== "consumable"
	);

	const active = entitlements.filter((entitlement) => entitlement.active);

	// Everything they hold, or the most recently ended thing they held.
	const shown
		= active.length > 0
			? active
			: entitlements
					.toSorted(
						(a, b) =>
							new Date(b.entitled_until ?? b.created_at).getTime()
								- new Date(a.entitled_until ?? a.created_at).getTime()
					)
					.slice(0, 1);

	return (
		<>
			<SuccessMessage />
			<VisionMessage />
			{!native && (
				<div className="rounded-lg bg-brand-gradient px-6 py-4">
					<span className="font-montserrat text-lg text-white-10">
						{t("web_payment_issue")}
					</span>
				</div>
			)}
			{shown.length > 0 && (
				<div data-mask className="flex flex-col gap-4">
					<h1 className="text-2xl font-semibold">
						{t(active.length > 0 ? "active_subscription" : "inactive_subscription")}
					</h1>
					<div className="flex flex-col gap-6">
						{shown.map((entitlement) => (
							<div key={entitlement.id} className="flex flex-col gap-2">
								<div className="flex flex-col">
									<div className="flex items-center gap-2">
										<Sparkles className="inline size-5" />
										<span>{planNames.get(entitlement.plan_id) ?? entitlement.plan_id}</span>
									</div>
									<span className="ml-5 pl-2 text-sm text-black-30 dark:text-white-50 vision:text-white-50">
										<EntitlementStatus entitlement={entitlement} />
									</span>
								</div>
								<EntitlementButtons entitlement={entitlement} />
							</div>
						))}
					</div>
				</div>
			)}
			<div className="flex flex-col gap-8">
				{active.length > 0
					? (
							<ul className="text-lg">
								<li>
									👀
									{" "}
									<InlineLink href={urls.likes}>
										{t("premium_feature_likes")}
									</InlineLink>
								</li>
								<li>
									♾️
									{" "}
									<InlineLink href={urls.discover("dates")}>
										{t("premium_feature_unlimited")}
									</InlineLink>
								</li>
								<li>
									🎚️
									{" "}
									<InlineLink href={urls.settings.matchmaking()}>
										{t("premium_feature_priorities")}
									</InlineLink>
								</li>
								{advancedFilters && (
									<li>
										🏷️
										{" "}
										<InlineLink href={urls.settings.matchmaking()}>
											{t("advanced_filters")}
										</InlineLink>
									</li>
								)}
								<li>
									💃
									{" "}
									<InlineLink href={urls.settings.appearance}>
										{t("premium_feature_colors")}
									</InlineLink>
								</li>
							</ul>
						)
					: (
							<ul className="flex flex-col gap-4">
								<li className="flex flex-col">
									<span className="text-lg font-semibold">
										👀
										{" "}
										{t("premium_feature_likes")}
									</span>
									{t("premium_likes_description")}
								</li>
								<li className="flex flex-col">
									<span className="text-lg font-semibold">
										♾️
										{" "}
										{t("premium_feature_unlimited")}
									</span>
									{t("premium_unlimited_description")}
								</li>
								<li className="flex flex-col">
									<span className="text-lg font-semibold">
										🎚️
										{" "}
										{t("premium_feature_priorities")}
									</span>
									<span>
										{t("premium_priorities_description")}
										<span className="sentence-space">
											<InlineLink href={urls.settings.matchmaking()}>
												{t("check_this_out_for_free")}
											</InlineLink>
										</span>
									</span>
								</li>
								{advancedFilters && (
									<li className="flex flex-col">
										<span className="text-lg font-semibold">
											🏷️
											{" "}
											{t("advanced_filters")}
										</span>
										<span>
											{personality
												? vrTags
													? t("premium_advanced_filters_description")
													: t("premium_advanced_filters_description_without_vr")
												: vrTags
													? t("premium_advanced_filters_description_without_personality")
													: t("premium_advanced_filters_description_without_personality_or_vr")}
											<span className="sentence-space">
												<InlineLink href={urls.settings.matchmaking()}>
													{t("check_this_out_for_free")}
												</InlineLink>
											</span>
										</span>
									</li>
								)}
								<li className="flex flex-col">
									<span className="text-lg font-semibold">
										💃
										{" "}
										{t("premium_feature_colors")}
									</span>
									<span>
										{t("premium_colors_description")}
										<span className="sentence-space">
											<InlineLink href={urls.settings.appearance}>
												{t("check_this_out_for_free")}
											</InlineLink>
										</span>
									</span>
								</li>
							</ul>
						)}
				<MatchSubscriptionPlatform>
					<PlanList />
				</MatchSubscriptionPlatform>
				{" "}
			</div>
			<div className="flex flex-col gap-4">
				<p>
					{t("premium_support_us", {
						number: new Intl.NumberFormat(intlLocale(locale)).format(userCount)
					})}
					{" "}
					{entitlements.length > 0
						? t("premium_thanks")
						: t("premium_consider_subscribing")}
				</p>
				<p>
					{t(active.length > 0 ? "subscription_manage_hint" : "subscription_manage_hint_return")}
				</p>
			</div>
			<RestorePurchasesButton />
			<div className="text-center">
				<InlineLink href={urls.resources.paymentTerms}>
					{t("payment_terms_and_refund_policy")}
				</InlineLink>
			</div>
		</>
	);
};
