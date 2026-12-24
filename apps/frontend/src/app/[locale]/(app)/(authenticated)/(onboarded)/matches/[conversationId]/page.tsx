import { ChatTransitionPage } from "../chat-transition";
import { SplitLayout } from "../split-layout";
import type { Route } from "./+types/page";
import { Conversation } from "./conversation";

export default function ConversationPage({ params: { conversationId } }: Route.ComponentProps) {
	return (
		// Outside the layout's elements: React only animates a page in from the outermost one.
		<ChatTransitionPage page="chat-page">
			<SplitLayout activeConversationId={conversationId}>
				<Conversation id={conversationId} />
			</SplitLayout>
		</ChatTransitionPage>
	);
}
