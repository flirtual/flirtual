import type { ChatboxProps, ReferencedMessageSnapshot } from "@talkjs/react-components";
import { act, createElement } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);

let props: ChatboxProps;
vi.mock("@talkjs/react-components", () => ({
	Chatbox: (given: ChatboxProps) => {
		props = given;
		return null;
	}
}));
vi.mock("~/const", () => ({ talkjsAppId: "app" }));
vi.mock("./theme", () => ({ theme: {} }));

const { default: Chatbox } = await import("./chatbox");

it.each([
	["keeps the reply", { id: "message" } as ReferencedMessageSnapshot, "message"],
	["sends without the reply once its message is deleted", null, null]
])("%s", async (_, referencedMessage, expected) => {
	await act(async () => createRoot(document.createElement("div")).render(createElement(Chatbox, {
		userId: "me",
		conversationId: "conversation",
		colorScheme: "light",
		enterSendsMessage: true,
		fontSize: 16,
		placeholder: "",
		themeCustom: { matchMessage: "", people: {} }
	})));

	expect(await props.beforeSendMessage?.({ plaintext: "hi", content: [], referencedMessage })).toEqual({ referencedMessage: expected });
});
