import { Archive } from "lucide-react";
import { useCallback } from "react";
import type { FC } from "react";

import { User } from "~/api/user";
import { Button } from "~/components/button";
import {
	Dialog,
	DialogBody,
	DialogContent,
	DialogFooter,
	DialogHeader,
	DialogTitle
} from "~/components/dialog/dialog";
import { DropdownMenuItem } from "~/components/dropdown";
import { Form, FormButton } from "~/components/forms";
import { InputDateSelect, InputLabel } from "~/components/inputs";
import { useDialog } from "~/hooks/use-dialog";
import { useToast } from "~/hooks/use-toast";
import { useLocale } from "~/i18n";
import { intlLocale } from "~/i18n/languages";
import { mutate, userKey } from "~/query";

import { defaultRetention, formatRetention, isRetained, minimumRetention, retainedUntil } from "./retention";

const RetainDialog: FC<{ user: User; onClose: () => void }> = ({ user, onClose }) => {
	const toasts = useToast();
	const [locale] = useLocale();

	return (
		<Dialog
			defaultOpen
			onOpenChange={(open) => {
				if (!open) onClose();
			}}
		>
			<DialogContent onOpenAutoFocus={(event) => event.preventDefault()}>
				<DialogHeader>
					<DialogTitle>Retain account</DialogTitle>
				</DialogHeader>
				<DialogBody>
					<Form
						fields={{
							until: defaultRetention()
						}}
						className="flex flex-col gap-8"
						requireChange={false}
						onSubmit={async ({ until }) => {
							const newUser = await User.retain(user.id, { until: retainedUntil(until) });

							await mutate(userKey(user.id), newUser);
							toasts.add("Account retained");
							onClose();
						}}
					>
						{({ FormField }) => (
							<>
								{user.retainedUntil && (
									<p className="font-semibold">
										Retained until
										{" "}
										{formatRetention(user.retainedUntil, intlLocale(locale))}
										{" "}
										(UTC)
										{user.deletedAt && ", already deleted"}
										.
									</p>
								)}
								<FormField name="until">
									{(field) => (
										<>
											<InputLabel {...field.labelProps}>Retain until (UTC)</InputLabel>
											<InputDateSelect {...field.props} min={minimumRetention()} />
										</>
									)}
								</FormField>
								<DialogFooter>
									{user.retainedUntil && (
										<Button
											className="mr-auto"
											kind="tertiary"
											size="sm"
											onClick={async () => {
												const newUser = await User.releaseRetention(user.id).catch(toasts.addError);
												if (!newUser) return;

												await mutate(userKey(user.id), newUser);
												toasts.add("Retention released");
												onClose();
											}}
										>
											Release
										</Button>
									)}
									<Button kind="tertiary" size="sm" onClick={() => onClose()}>
										Cancel
									</Button>
									<FormButton size="sm">Retain</FormButton>
								</DialogFooter>
							</>
						)}
					</Form>
				</DialogBody>
			</DialogContent>
		</Dialog>
	);
};

export const RetainAction: FC<{ user: User }> = ({ user }) => {
	const { add, remove } = useDialog();

	const open = useCallback(() => {
		const dialog = <RetainDialog user={user} onClose={() => remove(dialog)} />;
		add(dialog);
	}, [user, add, remove]);

	return (
		<DropdownMenuItem asChild onSelect={open}>
			<button className="w-full gap-2" type="button">
				<Archive className="size-5" />
				{isRetained(user) ? "Account retained" : "Retain account"}
			</button>
		</DropdownMenuItem>
	);
};
