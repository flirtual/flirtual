import { act, createElement } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";

vi.stubGlobal("__COMMIT_ID__", "0000000");
vi.stubEnv("SSR", false);
vi.stubEnv("VITE_ORIGIN", "https://flirtual.test");
vi.stubEnv("VITE_API_URL", "https://api.flirtual.test/v1/");
vi.stubEnv("VITE_BRAND_ASSET_DOMAIN", "flirtual.test");
vi.stubEnv("VITE_BRAND_REPOSITORY_URL", "https://github.com/flirtual/flirtual");
vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

const { InputColor } = await import("./form");

async function type(text: string) {
	const onChange = vi.fn();
	const container = document.body.appendChild(document.createElement("div"));
	await act(async () => createRoot(container).render(createElement(InputColor, { value: "#ff8975", onChange })));

	const input = container.querySelector("input")!;
	input.focus();
	for (let length = 1; length <= text.length; length++) {
		await act(async () => {
			Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(input, text.slice(0, length));
			input.dispatchEvent(new Event("input", { bubbles: true }));
		});
	}
	const typed = onChange.mock.calls.flat();
	await act(async () => input.blur());

	return { typed, all: onChange.mock.calls.flat() };
}

it("waits for a whole colour code", async () => {
	const { typed, all } = await type("7bc5e1");
	expect(typed).toEqual(["#7bc5e1"]);
	expect(all).toEqual(typed);
});

it("spells out a short code on leaving the field", async () => {
	const { typed, all } = await type("7bc");
	expect(typed).toEqual([]);
	expect(all).toEqual(["#77bbcc"]);
});
