import type { FC, PropsWithChildren } from "react";
import { useTranslation } from "react-i18next";

import { blockUser } from "@flirtual/api-client";
import type { User } from "~/api/user";
import { Button } from "~/components/button";
import { DialogFooter } from "~/components/dialog/dialog";
import { invalidateMatch, invalidateQueues } from "~/hooks/use-queue";
import { useToast } from "~/hooks/use-toast";

import {
	AlertDialog,
	AlertDialogAction,
	AlertDialogCancel,
	AlertDialogContent,
	AlertDialogDescription,
	AlertDialogHeader,
	AlertDialogTitle
} from "../../dialog/alert";

export const BlockDialog: FC<PropsWithChildren<{ user: User }>> = ({
	user,
	children
}) => {
	const { t } = useTranslation();
	const toasts = useToast();

	return (
		<AlertDialog>
			{children}
			<AlertDialogContent>
				<AlertDialogHeader>
					<AlertDialogTitle>
						{t("block_name", {
							name: user.profile.display_name || user.profile.slug
						})}
					</AlertDialogTitle>
				</AlertDialogHeader>
				<AlertDialogDescription>{t("block_confirm_description")}</AlertDialogDescription>
				<DialogFooter>
					<AlertDialogCancel asChild>
						<Button kind="tertiary" size="sm">
							{t("cancel")}
						</Button>
					</AlertDialogCancel>
					<AlertDialogAction asChild>
						<Button
							size="sm"
							onClick={async () => {
								await blockUser({ path: { target_id: user.id } })
									.then(() => toasts.add(t("blocked_name", { name: user.profile.display_name || t("unnamed_user") })))
									.catch(toasts.addError);

								window.scrollTo({ top: 0, behavior: "smooth" });

								await Promise.all([
									invalidateMatch(user.id),
									invalidateQueues()
								]);
							}}
						>
							{t("block")}
						</Button>
					</AlertDialogAction>
				</DialogFooter>
			</AlertDialogContent>
		</AlertDialog>
	);
};
