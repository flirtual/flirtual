import { CreditCard, EyeOff, Scale, Trash2 } from "lucide-react";
import { Suspense } from "react";
import type { FC, PropsWithChildren } from "react";
import { useTranslation } from "react-i18next";

import { banPayments, deleteUser, shadowbanUser, unbanPayments, unbanUser, unshadowbanUser } from "@flirtual/api-client";
import type { User } from "~/api/user";
import { Button } from "~/components/button";
import {
	AlertDialog,
	AlertDialogAction,
	AlertDialogCancel,
	AlertDialogContent,
	AlertDialogDescription,
	AlertDialogHeader,
	AlertDialogTitle,
	AlertDialogTrigger
} from "~/components/dialog/alert";
import { DialogFooter } from "~/components/dialog/dialog";
import {
	DropdownMenuItem,
	DropdownMenuLabel,
	DropdownMenuSeparator,
	DropdownMenuSub,
	DropdownMenuSubContent
} from "~/components/dropdown";
import { InlineLink } from "~/components/inline-link";
import { useOptionalSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { standingChanged } from "~/moderation";
import { urls } from "~/urls";

import { RetainAction } from "./actions/retain";
import { isRetained } from "./actions/retention";
import { SuspendAction } from "./actions/suspend";
import { WarnAction } from "./actions/warn";

export const ProfileDropdownModerateSubmenu: FC<
	PropsWithChildren<{ user: User }>
> = ({ user, children }) => {
	const session = useOptionalSession();
	const toasts = useToast();
	const { t } = useTranslation();

	return (
		<DropdownMenuSub>
			{children}
			<Suspense>
				<DropdownMenuSubContent>
					<DropdownMenuLabel>Moderate</DropdownMenuLabel>
					<DropdownMenuSeparator />
					<SuspendAction user={user} />
					<WarnAction user={user} />
					{user.indef_shadowbanned_at
						? (
								<DropdownMenuItem
									asChild
									className="text-red-500"
									onClick={async () => {
										await unshadowbanUser({ path: { user_id: user.id } })
											.then(() => toasts.add(t("user_unshadowbanned")))
											.catch(toasts.addError);

										await standingChanged(user.id);
									}}
								>
									<button className="w-full gap-2" type="button">
										<EyeOff className="size-5" />
										Remove indef. shadowban
									</button>
								</DropdownMenuItem>
							)
						: (
								<DropdownMenuItem
									asChild
									className="text-red-500"
									onClick={async () => {
										await shadowbanUser({ path: { user_id: user.id } })
											.then(() => toasts.add(t("user_indefinitely_shadowbanned")))
											.catch(toasts.addError);

										await standingChanged(user.id);
									}}
								>
									<button className="w-full gap-2" type="button">
										<EyeOff className="size-5" />
										Indef. shadowban
									</button>
								</DropdownMenuItem>
							)}
					{session?.user.tags?.includes("admin") && (
						<>
							<DropdownMenuSeparator />
							<DropdownMenuItem
								asChild
								className="text-green-500"
								disabled={!user.banned_at}
								onClick={async () => {
									await unbanUser({ path: { user_id: user.id } })
										.then(() => toasts.add(t("user_unbanned")))
										.catch(toasts.addError);

									await standingChanged(user.id);
								}}
							>
								<button className="w-full gap-2" type="button">
									<Scale className="size-5" />
									Unban
								</button>
							</DropdownMenuItem>
							<RetainAction user={user} />
							{user.payments_banned_at
								? (
										<DropdownMenuItem
											asChild
											className="text-red-500"
											onClick={async () => {
												await unbanPayments({ path: { user_id: user.id } })
													.then(() => toasts.add(t("user_payments_unbanned")))
													.catch(toasts.addError);

												await standingChanged(user.id);
											}}
										>
											<button className="w-full gap-2" type="button">
												<CreditCard className="size-5" />
												Remove payments ban
											</button>
										</DropdownMenuItem>
									)
								: (
										<DropdownMenuItem
											asChild
											className="text-red-500"
											onClick={async () => {
												await banPayments({ path: { user_id: user.id } })
													.then(() => toasts.add(t("user_payments_banned")))
													.catch(toasts.addError);

												await standingChanged(user.id);
											}}
										>
											<button className="w-full gap-2" type="button">
												<CreditCard className="size-5" />
												Payments ban
											</button>
										</DropdownMenuItem>
									)}
							<AlertDialog>
								<AlertDialogTrigger asChild>
									<DropdownMenuItem
										className="w-full gap-2 text-red-500"
										disabled={isRetained(user)}
										onSelect={(event) => event.preventDefault()}
									>
										<Trash2 className="size-5" />
										Delete account
									</DropdownMenuItem>
								</AlertDialogTrigger>
								<AlertDialogContent>
									<AlertDialogHeader>
										<AlertDialogTitle>Are you absolutely sure?</AlertDialogTitle>
									</AlertDialogHeader>
									<AlertDialogDescription>
										This action cannot be undone. This action will permanently
										delete the account
										{" "}
										<InlineLink data-sensitive href={urls.profile(user)}>
											{user.profile.display_name || t("unnamed_user")}
										</InlineLink>
										{" "}
										and it will be unrecoverable.
									</AlertDialogDescription>
									<DialogFooter>
										<AlertDialogCancel asChild>
											<Button kind="tertiary" size="sm">
												Cancel
											</Button>
										</AlertDialogCancel>
										<AlertDialogAction asChild>
											<Button
												size="sm"
												onClick={async () => {
													await deleteUser({ path: { user_id: user.id } })
														.then(() => toasts.add(t("user_deleted")))
														.catch(toasts.addError);
												}}
											>
												Delete account
											</Button>
										</AlertDialogAction>
									</DialogFooter>
								</AlertDialogContent>
							</AlertDialog>
						</>
					)}
				</DropdownMenuSubContent>
			</Suspense>
		</DropdownMenuSub>
	);
};
