import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { act, createElement } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";

import type { User } from "~/api/user";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
vi.stubGlobal("scrollTo", vi.fn());

const blockUser = vi.hoisted(() => vi.fn());
const toasts = vi.hoisted(() => ({ add: vi.fn(), addError: vi.fn() }));

vi.mock("@flirtual/api-client/react-query", () => ({ blockUserMutation: () => ({ mutationFn: blockUser }) }));
vi.mock("~/hooks/use-toast", () => ({ useToast: () => toasts }));
vi.mock("~/hooks/use-queue", () => ({ invalidateMatch: vi.fn(), invalidateQueues: vi.fn() }));
vi.mock("react-i18next", () => ({ useTranslation: () => ({ t: (key: string) => key }) }));
vi.mock("~/components/button", () => ({
	Button: (props: Record<string, unknown>) => createElement("button", { type: "button", disabled: props.disabled as boolean, onClick: props.onClick as () => void }, props.children as string)
}));
vi.mock("~/components/dialog/dialog", () => ({ DialogFooter: ({ children }: any) => children }));
// Radix closes the dialog on the first tap, but its button stays mounted for the exit animation.
vi.mock("../../dialog/alert", () => {
	const Pass = ({ children }: any) => children;
	return {
		AlertDialog: Pass,
		AlertDialogAction: Pass,
		AlertDialogCancel: Pass,
		AlertDialogContent: Pass,
		AlertDialogDescription: Pass,
		AlertDialogHeader: Pass,
		AlertDialogTitle: Pass
	};
});

const { BlockDialog } = await import("./block");

// TanStack Query tells React about a mutation in a later task.
function settle(change: () => void) {
	return act(async () => {
		change();
		await new Promise((resolve) => setTimeout(resolve, 10));
	});
}
const tap = (button: HTMLButtonElement) => settle(() => button.click());

it("blocks once when the button is tapped twice, and again after a failure", async () => {
	const container = document.createElement("div");
	const user = { id: "someone", profile: { display_name: "Someone" } } as unknown as User;
	await act(async () => createRoot(container).render(createElement(QueryClientProvider, { client: new QueryClient() }, createElement(BlockDialog, { user }))));

	const button = [...container.querySelectorAll("button")].find(({ textContent }) => textContent === "block")!;

	let fail!: (reason: unknown) => void;
	blockUser.mockReturnValueOnce(new Promise((_, reject) => {
		fail = reject;
	}));

	await tap(button);
	await tap(button);
	expect(blockUser).toHaveBeenCalledTimes(1);

	await settle(() => fail(new Error("offline")));
	expect(toasts.addError).toHaveBeenCalledTimes(1);

	blockUser.mockResolvedValueOnce({});
	await tap(button);
	expect(blockUser).toHaveBeenCalledTimes(2);
});
