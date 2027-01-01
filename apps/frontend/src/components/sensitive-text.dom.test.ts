import { act, createElement } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";

import { SensitiveText } from "./sensitive-text";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
vi.mock("react-i18next", () => ({
	useTranslation: () => ({ t: (_: string, { name, status }: Record<string, string>) => `You ${status} ${name}.` })
}));

it("marks only the sensitive value", async () => {
	const container = document.createElement("div");
	await act(async () => createRoot(container).render(createElement(SensitiveText, {
		i18nKey: "you_responded_to_profile",
		sensitive: { name: "<b>Riley</b>" },
		values: { status: "liked" }
	})));

	expect(container.textContent).toBe("You liked <b>Riley</b>.");
	expect([...container.querySelectorAll("[data-sensitive]")].map(({ textContent }) => textContent)).toEqual(["<b>Riley</b>"]);
});
