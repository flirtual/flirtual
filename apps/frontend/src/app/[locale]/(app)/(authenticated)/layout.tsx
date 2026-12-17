import { Outlet } from "react-router";

import { mascot } from "~/brand";
import Flitty from "~/components/flitty";
import {
	DiscordSpamDialog,
	ModerationMessageDialog
} from "~/components/modals/moderator-message";
import { ShepherdProvider } from "~/components/shepherd";
import { fun } from "~/features";
import { NotificationProvider } from "~/hooks/use-notifications";
import { PurchaseProvider } from "~/hooks/use-purchase";
import { useSession } from "~/hooks/use-session";
import { RedirectBoundary } from "~/redirect";

export default function AuthenticatedLayout() {
	useSession();

	return (
		<PurchaseProvider>
			<ShepherdProvider>
				<NotificationProvider>
					<RedirectBoundary>
						<Outlet />
					</RedirectBoundary>
					<ModerationMessageDialog />
					<DiscordSpamDialog />
					{mascot && fun.includes("assistant") && <Flitty />}
				</NotificationProvider>
			</ShepherdProvider>
		</PurchaseProvider>
	);
}
