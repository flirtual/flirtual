import { Slot } from "@radix-ui/react-slot";
import { MoveRight, X } from "lucide-react";
import type { FC, PropsWithChildren, ReactNode, RefAttributes } from "react";
import { Trans, useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";

import type { Session } from "~/api/user";
import { InlineLink } from "~/components/inline-link";
import type { InlineLinkProps } from "~/components/inline-link";
import { TranslationPreviewSelect } from "~/components/translation-preview-select";
import { useLeakedPassword } from "~/hooks/use-leaked-password";
import { useOptionalSession } from "~/hooks/use-session";
import { useTranslationPreview } from "~/i18n";
import { urls } from "~/urls";

export const BannerLink: FC<PropsWithChildren<InlineLinkProps>> = ({
	href,
	children,
	...props
}) => (
	<InlineLink
		{...props}
		className="font-semibold before:absolute before:top-0 before:left-0 before:size-full"
		highlight={false}
		href={href}
	>
		{children}
	</InlineLink>
);

export type BannerProps = PropsWithChildren<{
	className?: string;
	icon?: ReactNode;
	onDismiss?: () => void;
}> & RefAttributes<HTMLDivElement>;

const defaultBannerIcon = <MoveRight />;

// Pages sized to the viewport, like a conversation's chatbox, leave room for the banner by this.
function publishBannerHeight(element: HTMLDivElement) {
	const root = document.documentElement;
	const observer = new ResizeObserver(([entry]) =>
		root.style.setProperty("--banner-height", `${entry.borderBoxSize[0].blockSize}px`));

	observer.observe(element);
	return () => {
		observer.disconnect();
		root.style.removeProperty("--banner-height");
	};
}

export function Banner({ children, className, ref, icon = defaultBannerIcon, onDismiss }: BannerProps) {
	const { t } = useTranslation();

	return (
		<div
			data-banner
			data-dark-backdrop
			className={twMerge(
				"relative z-30 flex w-full justify-center bg-black-70 text-white-20",
				className
			)}
			ref={ref}
		>
			<div className="relative flex w-full items-center justify-center py-4 pt-[max(calc(var(--safe-area-inset-top,0rem)+0.5rem),1rem)] pr-[calc(2rem+var(--content-inset-right,0rem))] pl-[calc(2rem+var(--content-inset-left,0rem))]" ref={publishBannerHeight}>
				<div className="relative flex items-center gap-4 font-montserrat leading-none desktop:text-lg">
					{icon && <Slot className="mt-[0.15rem] w-6 shrink-0 animate-bounce-x">{icon}</Slot>}
					<span>{children}</span>
					{onDismiss && (
						<button
							aria-label={t("close")}
							className="relative shrink-0 rounded-full p-1 focusable"
							type="button"
							onClick={onDismiss}
						>
							<X className="size-5" />
						</button>
					)}
				</div>
			</div>
		</div>
	);
}

const LeakedPasswordBanner: FC<{ session: Session }> = ({ session }) => {
	const [leaked, dismiss] = useLeakedPassword(session);
	if (!leaked) return null;

	return (
		<Banner onDismiss={() => void dismiss()}>
			<Trans
				components={{
					bannerLink: <BannerLink href={urls.settings.password} />
				}}
				i18nKey="leaked_password_banner"
			/>
		</Banner>
	);
};

export const AppBanner: FC = () => {
	const session = useOptionalSession();
	const preview = useTranslationPreview();

	// load bearing, do not remove.
	useTranslation();

	if (preview) {
		return (
			<Banner icon={null}>
				<span className="flex items-center gap-4 whitespace-nowrap">
					<span className="truncate">Previewing translation</span>
					<TranslationPreviewSelect className="w-60 shrink-0" />
				</span>
			</Banner>
		);
	}

	if (!session || session.user.ban) return null;

	if (!["finished_profile", "visible"].includes(session.user.status)) {
		return (
			<Banner>
				<Trans
					components={{
						bannerLink: (
							<BannerLink
								href={
									session.user.status === "registered"
										? "/onboarding/1"
										: "/finish/1"
								}
							/>
						)
					}}
					i18nKey="finish_profile_banner"
				/>
			</Banner>
		);
	}

	if (!session.user.email_confirmed_at) {
		return (
			<Banner>
				<Trans
					components={{
						bannerLink: <BannerLink href={urls.confirmEmail()} />
					}}
					i18nKey="confirm_email_banner"
				/>
			</Banner>
		);
	}

	return <LeakedPasswordBanner session={session} />;
};
