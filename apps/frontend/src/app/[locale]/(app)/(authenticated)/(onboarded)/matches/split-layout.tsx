import { Suspense } from "react";
import type { FC, PropsWithChildren } from "react";

import { debugPanel } from "~/components/debug/debug-panel";
import { SplitPanes } from "~/components/split-panes";
import { useBreakpoint } from "~/hooks/use-breakpoint";
import { useHasConversations } from "~/hooks/use-conversations";

import { ConversationAside } from "./aside";

const MatchesPanel = debugPanel(() => import("./debug-panel"));

// The match list beside the page in split layouts, once there are matches to list. Elsewhere it only
// shows with a conversation.
export const SplitLayout: FC<PropsWithChildren<{ activeConversationId?: string }>> = ({ activeConversationId, children }) => {
	const split = useBreakpoint("split");
	const hasConversations = useHasConversations();

	return (
		<>
			<MatchesPanel />
			<SplitPanes
				aside={(
					<Suspense>
						<ConversationAside activeConversationId={activeConversationId} />
					</Suspense>
				)}
				asideClassName="desktop:w-96"
				className="desktop:web-nav:grow-0"
				disabled={!(split && hasConversations) && !activeConversationId}
				mainClassName="desktop:max-w-152"
			>
				{children}
			</SplitPanes>
		</>
	);
};
