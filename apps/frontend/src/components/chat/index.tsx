import { useState } from "react";
import type { FC } from "react";
import { twMerge } from "tailwind-merge";

import type { User } from "~/api/user";
import { useOptionalSession } from "~/hooks/use-session";
import { lazy } from "~/lazy";
import type { ProspectKind } from "~/matchmaking";

import { frame } from "./frame";
import { hideKeyboardOnScroll } from "./keyboard";
import { anchorMessageLists } from "./scroll-anchor";
import { ChatSkeleton } from "./skeleton";
import { followStickyAvatars } from "./sticky-avatars";

let bodyLoaded = false;

function loadBody() {
	return import("./body").then(({ default: ChatBody }) => {
		bodyLoaded = true;
		return ChatBody;
	});
}

const ChatBody = lazy(loadBody, { fallback: <ChatSkeleton /> });

export function preloadChat() {
	void loadBody();
}

function followChat(element: HTMLDivElement) {
	const stopAvatars = followStickyAvatars(element);
	const stopAnchors = anchorMessageLists(element);
	const stopKeyboard = hideKeyboardOnScroll(element);

	return () => {
		stopAvatars();
		stopAnchors();
		stopKeyboard();
	};
}

export const Chat: FC<{
	conversationId: string;
	participants: Array<User>;
	kind?: ProspectKind;
} & React.ComponentProps<"div">> = ({ conversationId, participants, kind, className, ...props }) => {
	const session = useOptionalSession();
	const [first] = useState(() => ({ conversationId, bodyLoaded }));

	return (
		<div data-chatbox data-sensitive className={twMerge(frame, className)} {...props} ref={followChat}>
			{session && (
				<ChatBody
					key={conversationId}
					conversationId={conversationId}
					kind={kind}
					late={first.bodyLoaded || conversationId !== first.conversationId}
					me={session.user}
					participants={participants}
				/>
			)}
		</div>
	);
};
