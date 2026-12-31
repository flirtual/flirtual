import type { ConversationSnapshot, TalkSession } from "@talkjs/core";
import { beforeEach, expect, it, vi } from "vitest";

// The hook reaches the app's build-time constants through its imports.
vi.stubGlobal("__COMMIT_ID__", "0000000");
vi.stubEnv("SSR", false);
vi.stubEnv("VITE_ORIGIN", "https://flirtual.test");
vi.stubEnv("VITE_API_URL", "https://api.flirtual.test/v1/");
vi.stubEnv("VITE_BRAND_ASSET_DOMAIN", "flirtual.test");
vi.stubEnv("VITE_BRAND_REPOSITORY_URL", "https://github.com/flirtual/flirtual");

const { conversationsKey, queryClient } = await import("~/query");
const { conversationKey } = await import("./use-conversations");
const { followLastMessage } = await import("./use-talkjs");

const list = conversationsKey({ started: true });
const stale = () => queryClient.getQueryState(list)?.isInvalidated;

type LastMessage = { id: string; editedAt: number | null } | null;

function openConversation() {
	let notify: (snapshot: ConversationSnapshot | null) => void;

	followLastMessage({
		conversation: () => ({
			subscribe: (onSnapshot: typeof notify) => {
				notify = onSnapshot;
				return { unsubscribe: () => {} };
			}
		})
	} as unknown as TalkSession, "conversation");

	const update = (lastMessage: LastMessage, readUntil = 0) => notify({ lastMessage, readUntil } as ConversationSnapshot);
	return Object.assign(update, { remove: () => notify(null) });
}

beforeEach(() => void queryClient.setQueryData(list, { pages: [], pageParams: [] }));

it.each<[string, LastMessage]>([
	["sent", { id: "second", editedAt: null }],
	["edited", { id: "first", editedAt: 1 }],
	["deleted", null]
])("refreshes the lists when the last message is %s", (_, next) => {
	const update = openConversation();
	update({ id: "first", editedAt: null });
	expect(stale()).toBe(false);

	update(next);
	expect(stale()).toBe(true);
});

it("leaves the lists alone when only the read position moves", () => {
	const update = openConversation();
	update({ id: "first", editedAt: null }, 1);
	update({ id: "first", editedAt: null }, 2);
	expect(stale()).toBe(false);
});

// Bug: an unmatch left the open chat loading forever.
it("checks the open conversation again once they're no longer in it", () => {
	const open = conversationKey("conversation");
	queryClient.setQueryData(open, { id: "conversation" });

	const update = openConversation();
	update({ id: "first", editedAt: null });
	expect(queryClient.getQueryState(open)?.isInvalidated).toBe(false);

	update.remove();
	expect(queryClient.getQueryState(open)?.isInvalidated).toBe(true);
});
