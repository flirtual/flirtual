/* eslint-disable react-refresh/only-export-components */
import { addTransitionType, startTransition, ViewTransition } from "react";
import type { FC, MouseEvent, PropsWithChildren } from "react";

import { Link } from "~/components/link";
import type { LinkProps } from "~/components/link";
import { isDesktop, isSplit } from "~/hooks/use-breakpoint";
import { useLocale, useNavigate } from "~/i18n";
import { prefersReducedMotion } from "~/utilities";

import "./chat-transition.css";

export const chatTransitionStyles = ["Slide", "Expand"] as const;
export type ChatTransitionStyle = "Off" | (typeof chatTransitionStyles)[number];

const defaults: { style: ChatTransitionStyle; duration: number } = { style: "Slide", duration: 350 };
let current = defaults;

// For the debug panel to compare them.
export function setChatTransition(next: Partial<typeof defaults>) {
	current = { ...defaults, ...next };
	document.documentElement.dataset.chatTransition = current.style;
	document.documentElement.style.setProperty("--chat-transition-duration", `${current.duration}ms`);
}

type Direction = "chat-close" | "chat-open";

// Only navigations through here animate. React would miss one started by the browser, and iOS already
// animates its own swipes. With panes side by side, the list stays where it is.
export function withChatTransition(direction: Direction, navigate: () => Promise<void> | void) {
	if (current.style === "Off" || isDesktop() || isSplit() || prefersReducedMotion()) return void navigate();

	startTransition(async () => {
		addTransitionType(direction);
		if (current.style === "Expand") addTransitionType("chat-expand");
		await navigate();
	});
}

const shared = (name: string) => ({ default: "none", "chat-open": name, "chat-close": name });

export const ChatTransitionPage: FC<PropsWithChildren<{ page: "chat-list" | "chat-page" }>> = ({ page, children }) => (
	<ViewTransition default="none" enter={shared(page)} exit={shared(page)}>{children}</ViewTransition>
);

export const ChatTransitionBar: FC<PropsWithChildren> = ({ children }) => (
	<ViewTransition name="chat-bar" default="none" share={shared("chat-bar")}>{children}</ViewTransition>
);

export interface ChatTransitionPartProps {
	part: "avatar" | "name" | "surface";
	// Without one it stays put, as in a list beside its open chat, where both would claim the name.
	conversationId?: string;
}

export const ChatTransitionPart: FC<PropsWithChildren<ChatTransitionPartProps>> = ({ part, conversationId, children }) => {
	const name = `chat-${part}`;

	return conversationId
		? (
				<ViewTransition
					name={`${name}-${conversationId}`}
					default="none"
					share={part === "surface" ? { default: "none", "chat-expand": name } : shared(name)}
				>
					{children}
				</ViewTransition>
			)
		: children;
};

function opensElsewhere({ button, metaKey, ctrlKey, shiftKey, altKey }: MouseEvent) {
	return button !== 0 || metaKey || ctrlKey || shiftKey || altKey;
}

export const ChatLink: FC<{ href: string } & Omit<LinkProps, "href">> = ({ href, ...props }) => {
	const navigate = useNavigate();
	const [locale] = useLocale();

	return (
		<Link
			{...props}
			href={href}
			onClick={(event) => {
				if (opensElsewhere(event)) return;
				event.preventDefault();
				withChatTransition("chat-open", () => navigate(href, { locale }));
			}}
		/>
	);
};
