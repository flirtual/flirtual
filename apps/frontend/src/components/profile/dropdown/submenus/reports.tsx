import { Search, ShieldCheck } from "lucide-react";
import type { FC, PropsWithChildren } from "react";
import { useTranslation } from "react-i18next";

import { reviewReportsAgainst } from "@flirtual/api-client";
import { listReportsQueryKey } from "@flirtual/api-client/react-query";
import type { User } from "~/api/user";
import {
	DropdownMenuItem,
	DropdownMenuLabel,
	DropdownMenuSeparator,
	DropdownMenuSub,
	DropdownMenuSubContent
} from "~/components/dropdown";
import { Link } from "~/components/link";
import { useOptionalSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { invalidate } from "~/query";
import { urls } from "~/urls";

export const ProfileDropdownReportsSubmenu: FC<
	PropsWithChildren<{ user: User }>
> = ({ user, children }) => {
	const session = useOptionalSession();

	const toasts = useToast();
	const { t } = useTranslation();

	return (
		<DropdownMenuSub>
			{children}
			<DropdownMenuSubContent>
				<DropdownMenuLabel>Reports</DropdownMenuLabel>
				<DropdownMenuSeparator />
				<DropdownMenuItem asChild disabled={session?.user.id === user.id}>
					<Link
						className="gap-2"
						href={urls.moderation.queue({ tab: "reports", targetId: user.id })}
					>
						<Search className="size-5" />
						Created against user
					</Link>
				</DropdownMenuItem>
				<DropdownMenuItem asChild>
					<Link
						className="gap-2"
						href={urls.moderation.queue({ tab: "reports", userId: user.id })}
					>
						<Search className="size-5" />
						Created by user
					</Link>
				</DropdownMenuItem>
				<DropdownMenuSeparator />
				<DropdownMenuItem
					asChild
					className="text-green-500"
					disabled={session?.user.id === user.id}
				>
					<button
						className="inline-flex w-full gap-2"
						type="button"
						onClick={async () => {
							await reviewReportsAgainst({ body: { target_id: user.id } })
								.then(({ data: count }) => toasts.add(t("cleared_count_reports", { count })))
								.catch(toasts.addError);

							await invalidate({ queryKey: listReportsQueryKey() });
						}}
					>
						<ShieldCheck className="size-5" />
						Clear all
					</button>
				</DropdownMenuItem>
			</DropdownMenuSubContent>
		</DropdownMenuSub>
	);
};
