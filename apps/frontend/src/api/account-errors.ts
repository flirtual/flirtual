import { refreshModeratorMessage } from "~/hooks/use-moderator-message-refresh";
import { urls } from "~/urls";

// Some errors are about the account rather than the request that got them: a banned account is
// sent to the banned page, and an unacknowledged warning is shown again.
export function handleAccountErrors({ errors }: { errors: Array<{ code?: string }> }): Promise<never> | void {
	const codes = errors.map(({ code }) => code);
	if (codes.includes("warning_unacknowledged")) refreshModeratorMessage();

	if (codes.includes("account_banned") && !location.pathname.endsWith(urls.banned)) {
		location.href = urls.banned;

		// Never settles, so nothing shows an error while the page changes.
		return new Promise<never>(() => {});
	}
}
