import type { CustomerInfo, PurchasesPackage } from "@revenuecat/purchases-capacitor";
import { captureException } from "@sentry/react-router";
import { useMutation } from "@tanstack/react-query";
import {
	createContext,

	use,
	useCallback,
	useEffect,
	useMemo,
	useState
} from "react";
import type { FC, PropsWithChildren } from "react";
import { useTranslation } from "react-i18next";

import { apiErrorCode, reconcileEntitlements } from "@flirtual/api-client";
import { createCheckoutMutation, createPortalSessionMutation, listEntitlementsQueryKey, reconcileEntitlementsMutation } from "@flirtual/api-client/react-query";
import { getChargebee } from "~/api/chargebee";
import { errorText } from "~/api/error-text";
import { rcAppleKey, rcGoogleKey } from "~/const";
import { ExpectedError } from "~/expected-error";
import { useLocale, useNavigate } from "~/i18n";
import { invalidate, queryClient, sessionKey } from "~/query";
import { urls } from "~/urls";

import { useDevice } from "./use-device";
import { plansOptions } from "./use-plans";
import { useSession } from "./use-session";
import { useToast } from "./use-toast";

interface PurchaseContext {
	purchase: (planId?: string) => Promise<void>;
	restore: () => Promise<boolean>;
	packages: Array<PurchasesPackage>;
}

const PurchaseContext = createContext<PurchaseContext>({} as PurchaseContext);

async function getPurchaseModule() {
	return import("@revenuecat/purchases-capacitor");
}

let configurePromise: Promise<void> | null = null;

async function ensureConfigured(
	platform: "android" | "apple",
	appUserID: string
) {
	if (!configurePromise) {
		configurePromise = (async () => {
			try {
				const { Purchases } = await getPurchaseModule();
				await Purchases.configure({
					apiKey: platform === "apple" ? rcAppleKey : rcGoogleKey,
					appUserID
				});
			}
			catch (reason) {
				configurePromise = null;
				throw reason;
			}
		})();
	}
	return configurePromise;
}

async function ensureIdentified(appUserID: string) {
	const { Purchases } = await getPurchaseModule();
	const { appUserID: current } = await Purchases.getAppUserID();
	if (current === appUserID) return;
	await Purchases.logIn({ appUserID });
}

// What a purchase changes: the session's Premium, and the subscription page's entitlements.
async function invalidatePurchases() {
	await Promise.all([
		invalidate({ queryKey: sessionKey() }),
		invalidate({ queryKey: listEntitlementsQueryKey() })
	]);
}

const reconciled = new Set<string>();

// Out-of-app purchases don't reach the user's customer until the SDK syncs them.
async function reconcileUnseen(customerInfo: CustomerInfo) {
	const entitlement = customerInfo.entitlements.active.premium;
	if (!entitlement) return;

	const key = `${entitlement.productIdentifier}:${entitlement.latestPurchaseDate}`;
	if (reconciled.has(key)) return;
	reconciled.add(key);

	try {
		await reconcileEntitlements();
	}
	catch (reason) {
		reconciled.delete(key);
		throw reason;
	}
	await invalidatePurchases();
}

interface RevenueCatError extends Error {
	code?: string;
	// What the App Store or Google Play answered, when they did.
	storeError?: { code: number; domain: string; message: string };
	underlyingErrorMessage?: string;
}

// RevenueCat's own message is the same whatever went wrong, so attach what the App Store or
// Google Play said as the cause, for Sentry.
function withPurchaseErrorDetails(reason: RevenueCatError): RevenueCatError {
	const { storeError, underlyingErrorMessage } = reason;
	// Not from RevenueCat, such as our own page failing to load after a purchase.
	if (underlyingErrorMessage === undefined) return reason;

	const cause = new Error(storeError
		? `${storeError.domain} ${storeError.code}: ${storeError.message}`
		: ["No error from the App Store or Google Play", underlyingErrorMessage].filter(Boolean).join(": "));
	cause.name = "AppStoreOrGooglePlayError";

	reason.cause ??= cause;
	return reason;
}

async function getPackage(revenuecatId: string) {
	const { Purchases } = await getPurchaseModule();
	return (await Purchases.getOfferings()).current?.availablePackages.find(
		(availablePackage) => availablePackage.identifier === revenuecatId
	);
}

export const PurchaseProvider: FC<PropsWithChildren> = ({ children }) => {
	const { apple, native, platform } = useDevice();

	const toasts = useToast();
	const navigate = useNavigate();
	const { t } = useTranslation();
	const [locale] = useLocale();

	const [packages, setPackages] = useState<Array<PurchasesPackage>>([]);

	const { user } = useSession();
	const { mutateAsync: checkout } = useMutation(createCheckoutMutation());
	const { mutateAsync: portalSession } = useMutation(createPortalSessionMutation());
	const { mutateAsync: reconcile } = useMutation(reconcileEntitlementsMutation());

	const revenuecatId = user?.revenuecat_id;

	useEffect(() => {
		if (!revenuecatId || !native) return;
		let cancelled = false;

		if (platform === "web") return;

		void (async () => {
			await ensureConfigured(platform, revenuecatId);
			if (cancelled) return;
			await ensureIdentified(revenuecatId);
			if (cancelled) return;
			const { Purchases, PURCHASES_ERROR_CODE } = await getPurchaseModule();
			const offerings = await Purchases.getOfferings().catch((reason: RevenueCatError) => {
				if (reason.code !== PURCHASES_ERROR_CODE.CONFIGURATION_ERROR) throw reason;

				// The plans page falls back to our own prices, so this isn't an error for them yet.
				captureException(withPurchaseErrorDetails(reason), { level: "info", tags: { stage: "offerings" } });
				return null;
			});
			if (cancelled) return;
			setPackages(offerings?.current?.availablePackages ?? []);
		})();

		return () => {
			cancelled = true;
		};
	}, [platform, native, revenuecatId]);

	const hasPremium = user ? !!user.premium : false;

	useEffect(() => {
		if (!revenuecatId || !native || hasPremium) return;
		if (platform === "web") return;

		let cancelled = false;
		let listener: string | null = null;

		const onCustomerInfo = (customerInfo: CustomerInfo) => {
			if (cancelled) return;
			reconcileUnseen(customerInfo).catch(() => {});
		};

		void (async () => {
			await ensureConfigured(platform, revenuecatId);
			await ensureIdentified(revenuecatId);
			if (cancelled) return;

			const { Purchases } = await getPurchaseModule();
			const callbackId = await Purchases.addCustomerInfoUpdateListener(onCustomerInfo);
			if (cancelled) {
				await Purchases.removeCustomerInfoUpdateListener({ listenerToRemove: callbackId });
				return;
			}
			listener = callbackId;

			const { customerInfo } = await Purchases.getCustomerInfo();
			onCustomerInfo(customerInfo);
		})();

		return () => {
			cancelled = true;
			if (!listener) return;

			const listenerToRemove = listener;
			void getPurchaseModule().then(({ Purchases }) =>
				Purchases.removeCustomerInfoUpdateListener({ listenerToRemove })
			);
		};
	}, [platform, native, revenuecatId, hasPremium]);

	const purchase = useCallback(
		async (planId?: string): Promise<void> => {
			// Shown to the user; the English cause still reaches Sentry.
			const fail = (key: "checkout_not_available" | "plan_not_available", cause: unknown) =>
				new Error(t(`errors.${key}`), { cause });

			if (!native) {
				const chargebee = await getChargebee().catch((reason) => {
					throw fail("checkout_not_available", reason);
				});

				if (planId) {
					await new Promise<void>((resolve, reject) => {
						chargebee.openCheckout({
							hostedPage: () =>
								checkout({ body: { plan_id: planId } }).catch((reason) => {
									const code = apiErrorCode(reason);
									if (code) throw new Error(errorText(t, code), { cause: reason });
									throw reason;
								}),
							success: () => {
								void (async () => {
									await invalidatePurchases();
									await navigate(urls.subscription.success);
									resolve();
								})();
							},
							error: reject,
							close: () => resolve()
						});
					});
					return;
				}

				chargebee.setPortalSession(() => portalSession({}));
				const portal = chargebee.createChargebeePortal();
				await new Promise<void>((resolve) => {
					portal.open({
						close: () => {
							void invalidatePurchases();
							resolve();
						}
					});
				});
				return;
			}

			if (!revenuecatId) throw fail("plan_not_available", new Error("Not logged in"));
			if (platform === "web") throw fail("checkout_not_available", new Error("Unsupported platform"));

			await ensureConfigured(platform, revenuecatId);
			await ensureIdentified(revenuecatId);

			const { Purchases, PURCHASES_ERROR_CODE } = await getPurchaseModule();

			const { appUserID } = await Purchases.getAppUserID();
			if (appUserID !== revenuecatId) throw fail("plan_not_available", new Error("Identity mismatch"));

			const { customerInfo } = await Purchases.getCustomerInfo();

			if (!planId && customerInfo.managementURL) {
				window.open(customerInfo.managementURL, "_blank");
				return;
			}

			const plans = await queryClient.fetchQuery(plansOptions(locale));
			const plan = plans.find((plan) => plan.id === planId);

			if (!plan || !plan.google_id || !plan.apple_id || !plan.revenuecat_id)
				throw fail("plan_not_available", new Error("Plan not available"));

			const productId = apple ? plan.apple_id : plan.google_id;

			if (
				customerInfo.activeSubscriptions.includes(productId)
				&& customerInfo.managementURL
			) {
				window.open(customerInfo.managementURL, "_blank");
				return;
			}

			const aPackage = await getPackage(plan.revenuecat_id).catch((reason: RevenueCatError) => {
				throw fail("plan_not_available", withPurchaseErrorDetails(reason));
			});

			if (!aPackage) throw fail("plan_not_available", new Error("Package not available"));

			await Purchases.purchasePackage({ aPackage })
				.then(async () => {
					await invalidatePurchases();
					await navigate(urls.subscription.success);
				})
				.catch((reason: RevenueCatError) => {
					// Backed out of, or not allowed on this device, such as by parental controls.
					const declined = reason.code === PURCHASES_ERROR_CODE.PURCHASE_CANCELLED_ERROR
						|| reason.code === PURCHASES_ERROR_CODE.PURCHASE_NOT_ALLOWED_ERROR;

					toasts.addError(declined ? new ExpectedError(reason.message, { cause: reason }) : withPurchaseErrorDetails(reason));
				});
		},
		[native, locale, apple, platform, toasts, navigate, revenuecatId, t, checkout, portalSession]
	);

	const restore = useCallback(async (): Promise<boolean> => {
		if (!native || platform === "web" || !revenuecatId)
			throw new Error(t("errors.checkout_not_available"));

		await ensureConfigured(platform, revenuecatId);
		await ensureIdentified(revenuecatId);

		const { Purchases } = await getPurchaseModule();

		const { appUserID } = await Purchases.getAppUserID();
		if (appUserID !== revenuecatId) throw new Error(t("errors.plan_not_available"));

		const { customerInfo } = await Purchases.restorePurchases();
		await reconcile({});
		await invalidatePurchases();

		return !!customerInfo.entitlements.active.premium;
	}, [native, platform, revenuecatId, t, reconcile]);

	return (
		<PurchaseContext
			value={useMemo(() => ({
				purchase,
				restore,
				packages
			}), [packages, purchase, restore])}
		>
			{children}
		</PurchaseContext>
	);
};

// eslint-disable-next-line react-refresh/only-export-components
export function usePurchase() {
	return use(PurchaseContext);
}
