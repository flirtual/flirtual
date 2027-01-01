import { useMutation } from "@tanstack/react-query";
import type { FC, PropsWithChildren } from "react";
import { useTranslation } from "react-i18next";

import { blockUserMutation } from "@flirtual/api-client/react-query";
import type { User } from "~/api/user";
import { Button } from "~/components/button";
import { DialogFooter } from "~/components/dialog/dialog";
import { SensitiveText } from "~/components/sensitive-text";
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

	const { isPending, mutate: block } = useMutation({
		...blockUserMutation(),
		onSuccess: () => toasts.add({
			children: <SensitiveText i18nKey="blocked_name" sensitive={{ name: user.profile.display_name || t("unnamed_user") }} />,
			value: t("blocked_name", { name: user.profile.display_name || t("unnamed_user") })
		}),
		onError: toasts.addError,
		onSettled: () => {
			window.scrollTo({ top: 0, behavior: "smooth" });

			return Promise.all([
				invalidateMatch(user.id),
				invalidateQueues()
			]);
		}
	});

	return (
		<AlertDialog>
			{children}
			<AlertDialogContent>
				<AlertDialogHeader>
					<AlertDialogTitle>
						<SensitiveText i18nKey="block_name" sensitive={{ name: user.profile.display_name || user.profile.slug }} />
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
							// Still takes taps while the dialog closes, and a second block is refused.
							disabled={isPending}
							size="sm"
							onClick={() => block({ path: { user_id: user.id } })}
						>
							{t("block")}
						</Button>
					</AlertDialogAction>
				</DialogFooter>
			</AlertDialogContent>
		</AlertDialog>
	);
};
