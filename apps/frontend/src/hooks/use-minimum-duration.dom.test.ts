import { act, createElement } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, beforeEach, expect, it, vi } from "vitest";

import { useMinimumDuration } from "./use-minimum-duration";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

beforeEach(() => vi.useFakeTimers());
afterEach(() => vi.useRealTimers());

function render(active: boolean) {
	const container = document.createElement("div");
	const root = createRoot(container);

	const Held = ({ active }: { active: boolean }) => String(useMinimumDuration(active, 1000));
	const update = (active: boolean) => act(() => root.render(createElement(Held, { active })));

	update(active);
	return { container, update };
}

it("ends with an activity that outlasts the duration", () => {
	const { container, update } = render(true);

	act(() => vi.advanceTimersByTime(1500));
	expect(container.textContent).toBe("true");

	update(false);
	act(() => vi.advanceTimersByTime(1000));
	expect(container.textContent).toBe("false");
});

it("holds a shorter activity for the whole duration", () => {
	const { container, update } = render(false);
	expect(container.textContent).toBe("false");

	update(true);
	act(() => vi.advanceTimersByTime(200));
	update(false);
	expect(container.textContent).toBe("true");

	act(() => vi.advanceTimersByTime(800));
	expect(container.textContent).toBe("false");
});
