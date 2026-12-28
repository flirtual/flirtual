import { act, createElement } from "react";
import { createRoot } from "react-dom/client";
import { MemoryRouter } from "react-router";
import { beforeEach, expect, it, vi } from "vitest";

vi.stubGlobal("__COMMIT_ID__", "0000000");
vi.stubEnv("SSR", false);
vi.stubEnv("VITE_ORIGIN", "https://flirtual.test");
vi.stubEnv("VITE_API_URL", "https://api.flirtual.test/v1/");
vi.stubEnv("VITE_BRAND_ASSET_DOMAIN", "flirtual.test");
vi.stubEnv("VITE_BRAND_REPOSITORY_URL", "https://github.com/flirtual/flirtual");
vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

const createSupportTicket = vi.hoisted(() => vi.fn());
vi.mock("@flirtual/api-client", async (original) => ({
	...await original<typeof import("@flirtual/api-client")>(),
	createSupportTicket
}));
vi.mock("react-i18next", async (original) => {
	const t = (key: Array<string> | string) => [key].flat()[0];
	return { ...await original<typeof import("react-i18next")>(), useTranslation: () => ({ t }) };
});
vi.mock("~/hooks/use-session", () => ({
	useOptionalSession: () => ({
		user: { email: "sample@flirtual.test", profile: { display_name: "Sample" } }
	})
}));

const { SupportContactForm } = await import("./contact-form");

Element.prototype.scrollIntoView = vi.fn();

beforeEach(() => createSupportTicket.mockReset());

function fileOf(size: number) {
	const file = new File([], `${size}.mp4`, { type: "video/mp4" });
	Object.defineProperty(file, "size", { value: size });
	return file;
}

async function submitWith(files: Array<File>) {
	const onSent = vi.fn();
	const container = document.createElement("div");
	await act(async () =>
		createRoot(container).render(
			createElement(MemoryRouter, null, createElement(SupportContactForm, { onSent }))
		));

	const input = container.querySelector<HTMLInputElement>("input[type=file]")!;
	Object.defineProperty(input, "files", { value: files });
	await act(async () => input.dispatchEvent(new Event("change", { bubbles: true })));
	await act(async () =>
		container.querySelector("form")!.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true })));

	const attachments = input.parentElement!.parentElement!;
	return { onSent, message: attachments.lastElementChild!.textContent };
}

it("says when the attachments are too large, without sending them", async () => {
	const { message, onSent } = await submitWith([fileOf(15_000_000), fileOf(1)]);

	expect(message).toBe("errors.attachments_too_large");
	expect(createSupportTicket).not.toHaveBeenCalled();
	expect(onSent).not.toHaveBeenCalled();
});

it("sends attachments right at the limit", async () => {
	const files = [fileOf(14_999_999), fileOf(1)];
	const { onSent } = await submitWith(files);

	expect(createSupportTicket).toHaveBeenCalledExactlyOnceWith({
		body: {
			name: "Sample",
			email: "sample@flirtual.test",
			subject: "",
			description: "",
			attachments: files,
			group: undefined,
			captcha: undefined
		}
	});
	expect(onSent).toHaveBeenCalledExactlyOnceWith("sample@flirtual.test");
});
