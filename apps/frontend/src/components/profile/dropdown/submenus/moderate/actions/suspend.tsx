import { queryOptions, useSuspenseQueries } from "@tanstack/react-query";
import { Gavel, Languages } from "lucide-react";
import { useCallback, useMemo } from "react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { useSearchParams } from "react-router";
import { withSuspense } from "with-suspense";

import { banReasonsOptions, byId, languagesOptions } from "~/api/data";
import type { ProspectKind } from "~/api/matchmaking";
import { OpenAI } from "~/api/openai";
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
import { Form, FormButton, FormMessage } from "~/components/forms";
import { InputLabel, InputSelect, InputTextArea } from "~/components/inputs";
import { UserThumbnail } from "~/components/user-avatar";
import { useDialog } from "~/hooks/use-dialog";
import { useGlobalEventListener } from "~/hooks/use-event-listener";
import { useQueue } from "~/hooks/use-queue";
import { useToast } from "~/hooks/use-toast";
import { defaultLocale, useLocale } from "~/i18n";
import { intlLocale } from "~/i18n/languages";
import { mutate, queryClient, userKey } from "~/query";

const openOverlaySelector = "[role=\"dialog\"][data-state=\"open\"], [role=\"alertdialog\"][data-state=\"open\"], [role=\"menu\"][data-state=\"open\"], [role=\"listbox\"][data-state=\"open\"]";

function isTyping(event: KeyboardEvent): boolean {
	return event.target instanceof HTMLElement
		&& (event.target.isContentEditable || event.target.matches("input, textarea, select"));
}

// The number row, then the start of the row below, by physical key so one typed with Shift still held counts.
const reasonKeys = [
	["Digit1", "Numpad1"],
	["Digit2", "Numpad2"],
	["Digit3", "Numpad3"],
	["Digit4", "Numpad4"],
	["Digit5", "Numpad5"],
	["Digit6", "Numpad6"],
	["Digit7", "Numpad7"],
	["Digit8", "Numpad8"],
	["Digit9", "Numpad9"],
	["Digit0", "Numpad0"],
	["Minus", "NumpadSubtract"],
	["Equal", "NumpadAdd"],
	["KeyQ"],
	["KeyW"],
	["KeyE"]
];

const ReasonShortcuts: FC<{ count: number; onSelect: (index: number) => void }> = ({ count, onSelect }) => {
	useGlobalEventListener(
		"document",
		"keydown",
		useCallback((event) => {
			if (event.ctrlKey || event.metaKey || event.altKey || isTyping(event)) return;
			if (document.querySelector("[role=\"listbox\"][data-state=\"open\"]")) return;

			const index = reasonKeys.findIndex((codes) => codes.includes(event.code));
			if (index === -1 || index >= count) return;

			event.preventDefault();
			onSelect(index);
		}, [count, onSelect])
	);

	return null;
};

const SuspendDialog: FC<{ user: User; onClose: () => void }> = withSuspense(({ user, onClose }) => {
	const toasts = useToast();

	const [query] = useSearchParams();
	const kind = (query.get("kind") || "love") as ProspectKind;

	const { forward: forwardQueue } = useQueue(kind);

	const [locale] = useLocale();

	const languageNames = useMemo(
		() => new Intl.DisplayNames(intlLocale(locale), { type: "language" }),
		[locale]
	);

	const [{ data: reasons }, { data: languages }] = useSuspenseQueries({
		queries: [banReasonsOptions({ locale }), queryOptions({ ...languagesOptions({ locale }), select: byId })]
	});
	const reasonsById = byId(reasons);
	const defaultReason = reasons[0]?.id;
	const { t } = useTranslation();

	const expectedLanguageName = languages[user.preferences?.language ?? defaultLocale]?.name
		?? languageNames.of(user.preferences?.language ?? defaultLocale)
		?? user.preferences?.language;

	return (
		<Dialog
			defaultOpen
			onOpenChange={(open) => {
				if (!open) {
					onClose();
				}
			}}
		>
			<DialogContent>
				<DialogHeader>
					<DialogTitle>Ban profile</DialogTitle>
				</DialogHeader>
				<DialogBody>
					<Form
						fields={{
							targetId: user.id,
							reasonId: defaultReason,
							message: (defaultReason && reasonsById[defaultReason]?.details) || ""
						}}
						className="flex flex-col gap-8"
						requireChange={false}
						onSubmit={async ({ targetId, reasonId, message }) => {
							const messageChanged = message !== reasonsById[reasonId]?.details;

							if (!messageChanged) {
								const targetLocale = user.preferences?.language ?? defaultLocale;
								const reasons = await queryClient.fetchQuery(banReasonsOptions({ locale: targetLocale }));

								message = reasons.find(({ id }) => id === reasonId)?.details || message;
							}

							const newTarget = await User.suspend(targetId, { reasonId, message });

							await mutate(userKey(user.id), newTarget);
							await forwardQueue();

							toasts.add(t("account_banned"));
							onClose();
						}}
					>
						{({ FormField, fields: { message, reasonId } }) => (
							<>
								<FormField name="targetId">
									{(field) => (
										<>
											<InputLabel {...field.labelProps}>Target</InputLabel>
											<div className="flex items-center gap-4">
												<UserThumbnail user={user} />
												<div className="flex flex-col">
													<span className="text-lg leading-none font-semibold">
														{user.profile.displayName || t("unnamed_user")}
													</span>
													<span className="font-mono text-sm brightness-75">
														{user.id}
													</span>
												</div>
											</div>
										</>
									)}
								</FormField>
								<FormField name="reasonId">
									{({ props }) => (
										<InputSelect
											{...props}
											options={reasons.map(({ id, name }) => ({ id, name: name || id }))}
											onChange={(value) => {
												props.onChange(value);
												message.props.onChange(
													reasonsById[value]?.details || ""
												);
											}}
										/>
									)}
								</FormField>
								<ReasonShortcuts
									count={reasons.length}
									onSelect={(index) => {
										const reason = reasons[index];
										if (!reason) return;

										reasonId.props.onChange(reason.id);
										message.props.onChange(reason.details || "");
									}}
								/>
								<FormField name="message">
									{(field) => (
										<>
											<InputLabel {...field.labelProps}>Message</InputLabel>
											<InputTextArea
												{...field.props}
												placeholder="Write a custom ban reason for the user."
												rows={6}
											/>
										</>
									)}
								</FormField>
								{message.props.value !== reasonsById[reasonId.props.value]?.details
									&& user.preferences?.language && user.preferences?.language !== locale && (
									<div className="flex flex-col gap-4">
										<FormMessage size="sm" type="warning">
											Custom messages are not automatically translated.
											{" "}
											Please translate to the user's preferred language (
											{expectedLanguageName}
											) before sending. Double check the translation for accuracy!
										</FormMessage>
										<Button
											Icon={Languages}
											size="sm"
											onClick={async () => {
												const { text } = await OpenAI.translate({
													language: user.preferences?.language ?? defaultLocale,
													text: message.props.value
												});

												message.props.onChange(text);
											}}
										>
											Translate to
											{" "}
											{expectedLanguageName}
										</Button>
									</div>
								)}
								<DialogFooter>
									<Button
										kind="tertiary"
										size="sm"
										onClick={() => onClose()}
									>
										Cancel
									</Button>
									<FormButton size="sm">Yonk</FormButton>
								</DialogFooter>
							</>
						)}
					</Form>
				</DialogBody>
			</DialogContent>
		</Dialog>
	);
});

function canSuspend(user: User): boolean {
	return !user.bannedAt && !user.tags?.includes("review");
}

function useOpenSuspendDialog(user: User) {
	const { add, remove } = useDialog();

	return useCallback(() => {
		const dialog = <SuspendDialog user={user} onClose={() => remove(dialog)} />;
		add(dialog);
	}, [user, add, remove]);
}

// Shift+B opens the ban dialog; a key from `reasonKeys` after it picks that reason.
export const SuspendShortcut: FC<{ user: User }> = ({ user }) => {
	const open = useOpenSuspendDialog(user);
	const enabled = canSuspend(user);

	useGlobalEventListener(
		"document",
		"keydown",
		useCallback((event) => {
			if (
				event.code !== "KeyB"
				|| !event.shiftKey
				|| event.ctrlKey
				|| event.metaKey
				|| event.altKey
				|| event.repeat
				|| isTyping(event)
				|| document.querySelector(openOverlaySelector)
			)
				return;

			event.preventDefault();
			open();
		}, [open]),
		enabled
	);

	return null;
};

export const SuspendAction: FC<{ user: User }> = ({ user }) => {
	const open = useOpenSuspendDialog(user);

	return (
		<DropdownMenuItem
			asChild
			className="text-red-500"
			disabled={!canSuspend(user)}
			onSelect={open}
		>
			<button className="w-full gap-2" type="button">
				<Gavel className="size-5" />
				Ban
			</button>
		</DropdownMenuItem>
	);
};
