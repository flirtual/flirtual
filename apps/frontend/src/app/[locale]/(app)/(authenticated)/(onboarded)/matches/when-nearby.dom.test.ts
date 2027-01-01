import { act, createElement } from "react";
import { createRoot } from "react-dom/client";
import { mockAllIsIntersecting, resetIntersectionMocking, setupIntersectionMocking } from "react-intersection-observer/test-utils";
import { afterEach, beforeEach, expect, it, vi } from "vitest";

vi.stubGlobal("__COMMIT_ID__", "0000000");
vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
vi.stubEnv("SSR", false);
vi.stubEnv("VITE_ORIGIN", "https://flirtual.test");
vi.stubEnv("VITE_API_URL", "https://api.flirtual.test/v1/");
vi.stubEnv("VITE_BRAND_ASSET_DOMAIN", "flirtual.test");
vi.stubEnv("VITE_BRAND_REPOSITORY_URL", "https://github.com/flirtual/flirtual");

const { queryClient, userKey } = await import("~/query");
const { WhenNearby } = await import("./when-nearby");

let root: ReturnType<typeof createRoot>;
let container: HTMLElement;

async function render() {
	container = document.createElement("div");
	root = createRoot(container);
	await act(async () => root.render(createElement(WhenNearby, { userId: "someone", reach: "inset-0", fallback: "placeholder" }, "person")));
}

beforeEach(() => setupIntersectionMocking(vi.fn));

afterEach(async () => {
	await act(async () => root.unmount());
	resetIntersectionMocking();
	queryClient.clear();
});

it("waits to show someone until they're nearly in sight, then keeps them", async () => {
	await render();
	expect(container.textContent).toBe("placeholder");

	await act(async () => mockAllIsIntersecting(true));
	expect(container.textContent).toBe("person");
});

it("shows someone who has already loaded straight away", async () => {
	queryClient.setQueryData(userKey("someone"), { id: "someone" });
	await render();
	expect(container.textContent).toBe("person");
});
