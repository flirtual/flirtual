import { act, createElement } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, beforeAll, expect, it, vi } from "vitest";

import { tolerateTranslation } from "./translated-dom";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

beforeAll(tolerateTranslation);
afterEach(() => document.documentElement.removeAttribute("class"));

// What Chrome does to each piece of text.
function translate(element: Element) {
	for (const node of [...element.childNodes]) {
		if (node.nodeType !== Node.TEXT_NODE) continue;

		const font = document.createElement("font");
		font.textContent = `${node.textContent} (translated)`;
		node.replaceWith(font);
	}
}

async function render() {
	const container = document.createElement("div");
	const root = createRoot(container);
	const Child = ({ icon, text }: { icon: boolean; text: boolean }) =>
		createElement("p", null, icon && createElement("i", null, "icon"), text && "text", createElement("b", null, "bold"));

	const update = (props: { icon: boolean; text: boolean }) => act(async () => root.render(createElement(Child, props)));
	await update({ icon: false, text: true });
	translate(container.querySelector("p")!);

	return { container, update };
}

it("survives React changing a translated page", async () => {
	document.documentElement.classList.add("translated-ltr");
	const { container, update } = await render();

	await update({ icon: true, text: true });
	expect(container.querySelector("i")).not.toBeNull();

	await update({ icon: true, text: false });
	expect(container.querySelector("b")).not.toBeNull();
});

it("still throws when nothing translated the page", async () => {
	const { update } = await render();
	await expect(update({ icon: false, text: false })).rejects.toThrow();
});
