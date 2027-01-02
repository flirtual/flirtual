import { QueryClientProvider } from "@tanstack/react-query";
import { act, createElement, useEffect } from "react";
import type { ReactNode } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, beforeEach, expect, it, vi } from "vitest";

vi.stubGlobal("__COMMIT_ID__", "0000000");
vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
vi.stubGlobal("scrollTo", vi.fn());
vi.stubEnv("SSR", false);
vi.stubEnv("VITE_ORIGIN", "https://flirtual.test");
vi.stubEnv("VITE_API_URL", "https://api.flirtual.test/v1/");
vi.stubEnv("VITE_BRAND_ASSET_DOMAIN", "flirtual.test");
vi.stubEnv("VITE_BRAND_REPOSITORY_URL", "https://github.com/flirtual/flirtual");

vi.mock("~/app/[locale]/(app)/(authenticated)/(onboarded)/discover/its-a-match", () => ({ ItsAMatch: () => null }));
vi.mock("~/app/[locale]/(app)/(authenticated)/(onboarded)/discover/out-of-likes-passes", () => ({ OutOfLikesPasses: () => null }));
vi.mock("~/components/profile", () => ({ preloadProfile: async () => {} }));
vi.mock("~/i18n", async (original) => ({ ...await original<object>(), useNavigate: () => navigate }));
vi.mock("./use-dialog", () => ({ useDialog: () => ({ add: () => {}, remove: () => {} }) }));
vi.mock("./use-toast", () => ({ useToast: () => ({ addError: () => {} }) }));
vi.mock("./use-unread-conversations", () => ({ useUnreadConversations: () => ({ setUnreadConversations: () => {} }) }));

const navigate = vi.hoisted(() => vi.fn());
const request = vi.fn<typeof fetch>();
vi.stubGlobal("fetch", request);

const { configureApiClient } = await import("@flirtual/api-client");
const { conversationsKey, queryClient, queueKey, relationshipKey, userKey } = await import("~/query");
const { useQueue } = await import("./use-queue");

configureApiClient({ origin: "https://api.flirtual.test" });

const queue = { previous: "before", next: ["someone", "after"], can_undo: true, pending: false };
const keys = {
	conversations: conversationsKey({ started: true }),
	user: userKey("someone"),
	relationship: relationshipKey("someone")
};

function stale() {
	return Object.entries(keys)
		.filter(([, queryKey]) => queryClient.getQueryState(queryKey)?.isInvalidated)
		.map(([name]) => name);
}

let current: ReturnType<typeof useQueue>;
let root: ReturnType<typeof createRoot>;

function Harness(): ReactNode {
	const queue = useQueue("love", "direct");
	useEffect(() => void (current = queue));
	return null;
}

async function answer(respond: () => void, body: object) {
	request.mockImplementation(async () => Response.json({ user_id: "someone", queue, ...body }));
	await act(async () => respond());
	await vi.waitFor(() => expect(stale()).toContain("relationship"));
}

beforeEach(async () => {
	queryClient.setQueryData(queueKey("love"), queue);
	queryClient.setQueryData(queueKey("friend"), queue);
	queryClient.setQueryData(keys.conversations, { pages: [], pageParams: [] });
	queryClient.setQueryData(keys.user, { id: "someone" });
	queryClient.setQueryData(keys.relationship, { matched: false });

	root = createRoot(document.createElement("div"));
	await act(async () => root.render(createElement(QueryClientProvider, { client: queryClient }, createElement(Harness))));
});

afterEach(async () => {
	await act(async () => root.unmount());
	queryClient.clear();
});

it.each(["like", "pass"] as const)("leaves the chat lists and the profile alone after a %s without a match", async (action) => {
	await answer(() => current[action]("someone"), { match: false, match_kind: null, conversation_id: null });
	expect(stale()).toEqual(["relationship"]);
});

it("refreshes the chat lists and the profile after a match", async () => {
	await answer(() => current.like("someone"), { match: true, match_kind: "love", conversation_id: "conversation" });
	expect(stale()).toEqual(["conversations", "user", "relationship"]);
});

it("refreshes the chat lists and the profile after an undo", async () => {
	await answer(() => current.undo(), { conversation_id: "conversation" });
	expect(stale()).toEqual(["conversations", "user", "relationship"]);
});

it("opens Browse when a like from a profile needs a finished profile first", async () => {
	const unfinished = { error: "finish_profile" };
	queryClient.setQueryData(queueKey("love"), unfinished);
	queryClient.setQueryData(queueKey("friend"), unfinished);
	request.mockImplementation(async () => Response.json({ errors: [{ code: "finish_profile" }] }, { status: 403 }));

	await act(async () => current.like("after"));
	await vi.waitFor(() => expect(navigate).toHaveBeenCalledWith("/dates"));
	expect(queryClient.getQueryData(queueKey("love"))).toEqual(unfinished);
});
