/* eslint-disable react-hooks-extra/no-unnecessary-use-prefix -- stand-ins for hooks */
import { act, createElement } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, expect, it, vi } from "vitest";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

const send = vi.fn();

// The composer alone: everything it reaches for the rest of the chat is stood in for.
vi.mock("react-i18next", () => ({ useTranslation: () => ({ t: (key: string) => key }) }));
vi.mock("~/api/klipy", () => ({}));
vi.mock("~/components/button", () => ({ Button: () => null }));
vi.mock("~/const", () => ({ klipyAppKey: "" }));
vi.mock("~/hooks/use-back-button", () => ({ useBackButton: () => {} }));
vi.mock("~/hooks/use-device", () => ({ useDevice: () => ({ native: false }) }));
vi.mock("~/query", () => ({ invalidate: () => {} }));
vi.mock("~/utilities", () => ({ opensKeyboard: () => true }));
vi.mock("./context", () => ({
	useChat: () => ({
		store: { send },
		conversationId: "conversation",
		me: { id: "me", profile: { interests: [] } },
		people: {},
		setReplyingTo: () => {}
	}),
	useChatState: () => ({ replyingTo: null })
}));
vi.mock("./custom-emojis", () => ({ customEmojis: {} }));
vi.mock("./emoji-picker", () => ({ EmojiPicker: () => null }));
vi.mock("./emoji-suggestions", () => ({
	EmojiSuggestions: () => null,
	suggestionQuery: () => null,
	useEmojiSuggestions: () => []
}));
vi.mock("./gif-interests", () => ({ interestQueries: [] }));
vi.mock("./gif-picker", () => ({ GifPicker: () => null }));
vi.mock("./reply", () => ({ ReplyBar: () => null }));
vi.mock("./store", () => ({ maxMessageLength: 10_000 }));

const { Composer } = await import("./composer");

const container = document.body.appendChild(document.createElement("div"));
const root = createRoot(container);

afterEach(() => act(() => root.render(null)));

// Typing as an IME does: the field's text changes under a composition that hasn't ended.
function compose(field: HTMLElement, text: string) {
	field.dispatchEvent(new CompositionEvent("compositionstart", { bubbles: true }));
	field.textContent = text;
	field.dispatchEvent(new InputEvent("input", { bubbles: true, isComposing: true }));
}

// Bug: a send while the keyboard still composed the last word (as Gboard does for every word)
// left the sent text in the field, and the composition's end put it back as the draft.
it("clears the field on a send made mid-composition, and keeps it clear when the composition ends", async () => {
	await act(() => root.render(createElement(Composer, { placeholder: "message" })));

	const field = container.querySelector<HTMLElement>("[role=textbox]")!;
	const button = container.querySelector<HTMLButtonElement>("button[aria-label=send_message]")!;

	await act(() => compose(field, "how are you"));
	await act(() => button.click());

	expect(send).toHaveBeenCalledWith({ text: "how are you", replyTo: null });
	expect(field.textContent).toBe("");

	await act(() => field.dispatchEvent(new CompositionEvent("compositionend", { bubbles: true })));

	expect([field.textContent, button.disabled]).toEqual(["", true]);
});

// The other half of the rule: the keyboard's own typing isn't redrawn under it.
it("leaves the field's nodes alone while the keyboard composes", async () => {
	await act(() => root.render(createElement(Composer, { placeholder: "message" })));

	const field = container.querySelector<HTMLElement>("[role=textbox]")!;

	await act(() => compose(field, "how are you"));
	const typed = field.firstChild as Text;

	// Drawn afresh, a line break at the end gets a node after it.
	await act(() => {
		typed.data = "how are you\n";
		field.dispatchEvent(new InputEvent("input", { bubbles: true, isComposing: true }));
	});

	expect([...field.childNodes]).toEqual([typed]);
});
