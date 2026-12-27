import { act, createElement } from "react";
import { createRoot } from "react-dom/client";
import { beforeEach, expect, it, vi } from "vitest";

import { ExpectedError } from "~/expected-error";

vi.stubGlobal("__COMMIT_ID__", "0000000");
vi.stubEnv("SSR", false);
vi.stubEnv("VITE_ORIGIN", "https://flirtual.test");
vi.stubEnv("VITE_API_URL", "https://api.flirtual.test/v1/");
vi.stubEnv("VITE_BRAND_ASSET_DOMAIN", "flirtual.test");
vi.stubEnv("VITE_BRAND_REPOSITORY_URL", "https://github.com/flirtual/flirtual");
vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

const captureException = vi.hoisted(() => vi.fn());
vi.mock("@sentry/react-router", () => ({ captureException }));
vi.mock("react-i18next", () => {
	const t = (key: Array<string> | string) => [key].flat()[0];
	return { useTranslation: () => ({ t }) };
});

const { ToastProvider, useToast } = await import("./use-toast");

beforeEach(() => captureException.mockClear());

async function addError(reason: unknown) {
	let toasts!: ReturnType<typeof useToast>;
	const Child = () => {
		toasts = useToast();
		return null;
	};

	const container = document.createElement("div");
	await act(async () => createRoot(container).render(createElement(ToastProvider, null, createElement(Child))));
	await act(async () => toasts.addError(reason));

	return container.textContent;
}

it("shows and reports an error", async () => {
	const error = new Error("broken");
	expect(await addError(error)).toBe("broken");
	expect(captureException).toHaveBeenCalledWith(error);
});

it("shows an expected error without reporting it", async () => {
	expect(await addError(new ExpectedError("declined"))).toBe("declined");
	expect(captureException).not.toHaveBeenCalled();
});

it("replaces a browser's own wording, and still reports it", async () => {
	expect(await addError(new DOMException("signal timed out", "TimeoutError"))).toBe("errors.internal_server_error");
	expect(captureException).toHaveBeenCalledOnce();
});
