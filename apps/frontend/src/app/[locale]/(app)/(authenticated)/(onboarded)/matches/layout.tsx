import { Outlet } from "react-router";

import { preloadConversations } from "~/hooks/use-conversations";
import { preloadLikesYouSummary } from "~/hooks/use-likes-you";

export const handle = {
	preload: () => Promise.all([
		preloadConversations(),
		preloadLikesYouSummary()
	])
};

export const clientLoader = handle.preload;

export default function ConversationsLayout() {
	return <Outlet />;
}

export { Loading as HydrateFallback } from "~/components/loading";
