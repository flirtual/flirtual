import ms from "ms" with { type: "macro" };
import { useEffect, useState } from "react";
import type { Dispatch, FC, ReactNode } from "react";
import { Trans, useTranslation } from "react-i18next";
import { withSuspense } from "with-suspense";

import { acknowledgeWarning, updateUser } from "@flirtual/api-client";
import LogoDark from "@flirtual/assets/logo-dark.svg";
import LogoLight from "@flirtual/assets/logo-light.svg";
import type { Session } from "~/api/user";
import * as brand from "~/brand";
import { Image } from "~/components/image";
import { useInterruption } from "~/hooks/use-interruption";
import { useModeratorMessageRefresh } from "~/hooks/use-moderator-message-refresh";
import { useOptionalSession, useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useNavigate } from "~/i18n";
import { invalidate, mutate, sessionKey } from "~/query";
import { urls } from "~/urls";

import { Button } from "../button";
import { DialogBody, DialogHeader, DialogTitle } from "../dialog/dialog";
import { DrawerOrDialog } from "../drawer-or-dialog";
import { InlineLink } from "../inline-link";

export const ModerationMessageDialog: FC = withSuspense(() => {
	const session = useOptionalSession();
	const toasts = useToast();
	const { t } = useTranslation();
	useModeratorMessageRefresh(() => invalidate({ queryKey: sessionKey() }));

	const active = useInterruption("moderator_message", !!session?.user.moderator_message);

	if (!active || !session?.user.moderator_message) return null;

	return (
		<TrustAndSafetyDialog
			onAcknowledge={async (silently = false) => {
				if (silently) {
					await mutate<Session>(sessionKey(), (session) => ({ ...session, user: { ...session.user, moderator_message: null } }));
					return;
				}

				await acknowledgeWarning({ path: { user_id: session.user.id } })
					.then(async ({ data: standing }) => {
						await toasts.add(t("message_acknowledged"));
						await mutate<Session>(sessionKey(), (session) => ({
							...session,
							user: { ...session.user, moderator_message: standing.moderator_message }
						}));
					})
					.catch(toasts.addError);
			}}
		>
			<span data-sensitive>{session.user.moderator_message}</span>
		</TrustAndSafetyDialog>
	);
});

export const DiscordSpamDialog: FC = withSuspense(() => {
	const session = useOptionalSession();

	const navigate = useNavigate();
	const toasts = useToast();

	const { t } = useTranslation();

	const active = useInterruption(
		"discord_spam",
		!!session?.user.tns_discord_in_biography
		&& new Date(session.user.tns_discord_in_biography).getTime() <= Date.now()
		&& !session.user.tags?.includes("moderator")
		&& !session.user.tags?.includes("admin")
	);

	const remindMeLater = async (quiet: boolean = false) => {
		if (!session) return;

		const tns_discord_in_biography = new Date(Date.now() + ms("30d")).toISOString();
		await updateUser({ path: { user_id: session.user.id }, body: { tns_discord_in_biography } });

		if (!quiet) toasts.add(t("you_will_be_reminded_in_number_days", { number: 30 }));
		await mutate<Session>(sessionKey(), (session) => ({ ...session, user: { ...session.user, tns_discord_in_biography } }));
	};

	if (!active) return null;

	return (
		<TrustAndSafetyDialog
			closable
			actions={(
				<div className="flex gap-2">
					<Button
						className="grow"
						size="sm"
						onClick={async () => {
							await remindMeLater(true);
							await navigate(urls.settings.bio);
						}}
					>
						{t("edit_profile")}
					</Button>
					<Button
						className="grow text-sm"
						kind="tertiary"
						size="sm"
						onClick={async () => {
							await remindMeLater();
						}}
					>
						{t("remind_me_later")}
					</Button>
				</div>
			)}
			onOpenChange={async (open) => {
				if (open) return;
				await remindMeLater();
			}}
		>
			<Trans
				components={{
					connectLink: <InlineLink href={urls.settings.connections} />,
				}}
				i18nKey="discord_in_bio_warning"
			/>
		</TrustAndSafetyDialog>
	);
});

const acknowledgeDelay = 5;

export const TrustAndSafetyDialog: FC<{
	children: ReactNode;
	onAcknowledge?: (silently?: boolean) => void;
	onOpenChange?: Dispatch<boolean>;
	actions?: ReactNode;
	closable?: boolean;
}> = ({ children, actions, closable = false, onAcknowledge, onOpenChange }) => {
	const { sudoer_id } = useSession();
	const { t } = useTranslation();
	const [wait, setWait] = useState(acknowledgeDelay);

	useEffect(() => {
		if (wait <= 0) return;
		const timeout = setTimeout(() => setWait((wait) => wait - 1), 1000);
		return () => clearTimeout(timeout);
	}, [wait]);

	return (
		<DrawerOrDialog open closable={closable} onOpenChange={onOpenChange}>
			<>
				<DialogHeader>
					<DialogTitle className="flex h-full items-center gap-2">
						<Image
							alt={brand.name}
							className="hidden h-fit w-24 dark:block desktop:block"
							height={1000}
							src={LogoLight}
							width={3468}
						/>
						<Image
							alt={brand.name}
							className="block h-fit w-24 dark:hidden desktop:hidden"
							height={1000}
							src={LogoDark}
							width={3468}
						/>
						<span>{t("trust_and_safety")}</span>
					</DialogTitle>
				</DialogHeader>
				<DialogBody>
					<div className="flex min-h-64 flex-col justify-between gap-4 px-2 desktop:max-w-lg">
						<div className="flex flex-col gap-4">
							<p className="font-nunito whitespace-pre-wrap">
								{children}
							</p>
						</div>
						<div className="flex flex-col gap-2">
							{actions || (
								<>
									{onAcknowledge && (
										<>
											<Button disabled={wait > 0} size="sm" onClick={() => onAcknowledge?.()}>
												{wait > 0 ? `${t("i_acknowledge")} (${wait})` : t("i_acknowledge")}
											</Button>
											{sudoer_id && (
												<Button kind="tertiary" size="sm" onClick={() => onAcknowledge?.(true)}>
													Close without acknowledging
												</Button>
											)}
										</>
									)}

								</>
							)}

							<span className="flex flex-row justify-center gap-4 font-nunito text-xs">
								<InlineLink href={urls.resources.communityGuidelines}>
									{t("community_guidelines")}
								</InlineLink>
								{urls.resources.contactDirect && (
									<InlineLink href={urls.resources.contactDirect}>
										{t("contact_us")}
									</InlineLink>
								)}
							</span>
						</div>
					</div>
				</DialogBody>
			</>
		</DrawerOrDialog>
	);
};
