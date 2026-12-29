import { act, createElement } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, beforeEach, expect, it, vi } from "vitest";

const mocks = vi.hoisted(() => ({
	addError: vi.fn(),
	captureException: vi.fn(),
	getOfferings: vi.fn(),
	purchasePackage: vi.fn()
}));

vi.mock("@sentry/react-router", () => ({ captureException: mocks.captureException }));
vi.mock("@revenuecat/purchases-capacitor", () => ({
	PURCHASES_ERROR_CODE: { CONFIGURATION_ERROR: "23", PURCHASE_CANCELLED_ERROR: "1", PURCHASE_NOT_ALLOWED_ERROR: "3" },
	Purchases: {
		configure: async () => {},
		getAppUserID: async () => ({ appUserID: "user" }),
		getCustomerInfo: async () => ({ customerInfo: { activeSubscriptions: [], entitlements: { active: {} } } }),
		addCustomerInfoUpdateListener: async () => "listener",
		removeCustomerInfoUpdateListener: async () => {},
		getOfferings: mocks.getOfferings,
		purchasePackage: mocks.purchasePackage
	}
}));
vi.mock("react-i18next", () => {
	const t = (key: string) => key;
	return { useTranslation: () => ({ t }) };
});
vi.mock("@flirtual/api-client", () => ({ apiErrorCode: () => {}, reconcileEntitlements: async () => {} }));
vi.mock("@flirtual/api-client/react-query", () => ({
	createCheckoutMutation: () => ({}),
	createPortalSessionMutation: () => ({}),
	listEntitlementsQueryKey: () => [],
	reconcileEntitlementsMutation: () => ({})
}));
vi.mock("@tanstack/react-query", () => ({ useMutation: () => ({ mutateAsync: async () => {} }) }));
vi.mock("~/api/chargebee", () => ({ getChargebee: async () => {} }));
vi.mock("~/api/error-text", () => ({ errorText: () => "" }));
vi.mock("~/const", () => ({ rcAppleKey: "apple", rcGoogleKey: "google" }));
vi.mock("~/i18n", () => ({ useLocale: () => ["en"], useNavigate: () => async () => {} }));
vi.mock("~/query", () => ({
	invalidate: async () => {},
	queryClient: { fetchQuery: async () => [{ id: "plan", google_id: "google", apple_id: "apple", revenuecat_id: "monthly" }] },
	sessionKey: () => []
}));
vi.mock("~/urls", () => ({ urls: { subscription: { success: "/" } } }));
vi.mock("./use-device", () => ({ useDevice: () => ({ apple: true, native: true, platform: "apple" }) }));
vi.mock("./use-plans", () => ({ plansOptions: () => ({}) }));
vi.mock("./use-session", () => ({ useSession: () => ({ user: { revenuecat_id: "user", premium: false } }) }));
vi.mock("./use-toast", () => ({ useToast: () => ({ addError: mocks.addError }) }));

const { PurchaseProvider, usePurchase } = await import("./use-purchase");

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

const unhandled = vi.fn();
// How RevenueCat's plugin rejects on iOS.
function revenueCatError(code: string, storeError?: object) {
	return Object.assign(new Error("There was a problem with the App Store."), {
		code,
		storeError,
		underlyingErrorMessage: "underlying"
	});
}
const failedRequest = { code: 2, domain: "SKErrorDomain", message: "Cannot connect" };

beforeEach(() => {
	vi.clearAllMocks();
	process.on("unhandledRejection", unhandled);
});
afterEach(() => void process.off("unhandledRejection", unhandled));

async function open() {
	let context!: ReturnType<typeof usePurchase>;
	const Child = () => {
		context = usePurchase();
		return null;
	};

	await act(async () => createRoot(document.createElement("div")).render(createElement(PurchaseProvider, null, createElement(Child))));
	await act(async () => new Promise((resolve) => setTimeout(resolve, 20)));
	return context;
}

it.each([
	["the request failed", failedRequest, "SKErrorDomain 2: Cannot connect"],
	["the App Store had no products", undefined, "No error from the App Store or Google Play: underlying"]
])("records why there are no App Store prices when %s", async (_, storeError, message) => {
	const reason = revenueCatError("23", storeError);
	mocks.getOfferings.mockRejectedValue(reason);

	const { packages, purchase } = await open();
	expect(unhandled).not.toHaveBeenCalled();
	expect(packages).toEqual([]);
	expect(mocks.captureException).toHaveBeenCalledExactlyOnceWith(reason, { level: "info", tags: { stage: "offerings" } });
	expect(reason.cause).toMatchObject({ name: "AppStoreOrGooglePlayError", message });

	await expect(purchase("plan")).rejects.toMatchObject({ message: "errors.plan_not_available", cause: reason });
});

it("still reports other failures to load prices", async () => {
	const reason = revenueCatError("2");
	mocks.getOfferings.mockRejectedValue(reason);

	await open();
	expect(unhandled).toHaveBeenCalledWith(reason, expect.anything());
});

it("reports what the App Store said when a purchase fails", async () => {
	mocks.getOfferings.mockResolvedValue({ current: { availablePackages: [{ identifier: "monthly" }] } });
	mocks.purchasePackage.mockRejectedValue(revenueCatError("2", failedRequest));

	const { purchase } = await open();
	await purchase("plan");
	expect(mocks.addError.mock.calls[0]?.[0]).toMatchObject({ message: "There was a problem with the App Store.", cause: { message: "SKErrorDomain 2: Cannot connect" } });
});
