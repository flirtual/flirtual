import { useState } from "react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";

import type { Entitlement } from "@flirtual/api-client";
import { premium } from "~/api/user";
import { Button } from "~/components/button";
import { useDevice } from "~/hooks/use-device";
import { managedElsewhere } from "~/hooks/use-entitlements";
import { usePlans } from "~/hooks/use-plans";
import { usePurchase } from "~/hooks/use-purchase";
import { useOptionalSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { urls } from "~/urls";

import { EntitlementMismatch } from "./platform-mismatch";

export const EntitlementButtons: FC<{ entitlement: Entitlement }> = ({
	entitlement
}) => {
	const session = useOptionalSession();
	const toasts = useToast();
	const { purchase } = usePurchase();
	const { native, platform } = useDevice();
	const plan = usePlans().find((plan) => plan.id === entitlement.plan_id);
	const [pendingAction, setPendingAction] = useState<
		"manage" | "resubscribe" | null
	>(null);
	const { t } = useTranslation();

	if (!session) return null;

	const showResubscribe
		= !premium(session.user)
			&& !entitlement.active
			&& entitlement.kind === "subscription"
			&& !!plan?.purchasable;

	const mismatch = managedElsewhere(entitlement, platform, native);

	const storeUrl
		= entitlement.store === "app_store" || entitlement.store === "play_store"
			? urls.manageSubscription[entitlement.store]
			: null;

	const manage
		= mismatch
			? null
			: entitlement.store === "chargebee"
				? !native
						? () => purchase()
						: null
				: entitlement.active && storeUrl
					? native
						? () => purchase()
						: async () => void window.open(storeUrl, "_blank")
					: null;

	if (!showResubscribe && !manage && !mismatch) return null;

	return (
		<div className="flex flex-wrap gap-2">
			{mismatch && <EntitlementMismatch entitlement={entitlement} />}
			{showResubscribe && (
				<Button
					disabled={pendingAction !== null}
					kind="primary"
					pending={pendingAction === "resubscribe"}
					size="sm"
					onClick={async () => {
						setPendingAction("resubscribe");
						await purchase(entitlement.plan_id).catch(toasts.addError);
						setPendingAction(null);
					}}
				>
					{t("resubscribe")}
				</Button>
			)}
			{manage && (
				<Button
					disabled={pendingAction !== null}
					kind={showResubscribe ? "secondary" : "primary"}
					pending={pendingAction === "manage"}
					size="sm"
					onClick={async () => {
						setPendingAction("manage");
						await manage().catch(toasts.addError);
						setPendingAction(null);
					}}
				>
					{t("manage")}
				</Button>
			)}
		</div>
	);
};

export const RestorePurchasesButton: FC = () => {
	const toasts = useToast();
	const { restore } = usePurchase();
	const { native, vision } = useDevice();
	const [pending, setPending] = useState(false);
	const { t } = useTranslation();

	if (!native || vision) return null;

	return (
		<Button
			className="self-center"
			kind="secondary"
			pending={pending}
			size="sm"
			onClick={async () => {
				setPending(true);
				await restore()
					.then((restored) => toasts.add(
						restored
							? t("purchases_restored")
							: { type: "warning", value: t("no_purchases_to_restore") }
					))
					.catch(toasts.addError);
				setPending(false);
			}}
		>
			{t("restore_purchases")}
		</Button>
	);
};
