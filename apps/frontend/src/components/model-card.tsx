import { ChevronLeft, Info, VenetianMask } from "lucide-react";
import { createContext, use } from "react";
import type { FC, PropsWithChildren } from "react";
import type React from "react";
import { useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";

import { InlineThemeSelect } from "~/app/[locale]/(app)/(authenticated)/settings/(account)/appearance/theme-preview";
import { version } from "~/const";
import { useBack } from "~/hooks/use-back";
import { revokeImpersonate, useOptionalSession } from "~/hooks/use-session";
import { urls } from "~/urls";
import { emptyObject } from "~/utilities";

import { InlineButton } from "./inline-button";
import { InlineLink } from "./inline-link";
import { InlineLanguageSelect } from "./inputs/specialized/language-select";
import { SupportButton } from "./layout/support-button";
import { Link } from "./link";
import { Logo } from "./logo";

const ModelCardBackContext = createContext<(() => void) | null>(null);

// Gives the cards below a back arrow in their titles on narrow screens. With nothing to go back
// to, it leads to the settings list, or the landing page when logged out.
export const ModelCardBack: FC<PropsWithChildren<{ fallback?: string }>> = ({ fallback, children }) => {
	const session = useOptionalSession();

	return (
		<ModelCardBackContext value={useBack(fallback ?? (session ? urls.settings.list() : urls.landing))}>
			{children}
		</ModelCardBackContext>
	);
};

export type ModelCardProps = {
	title?: React.ReactNode;
	titleProps?: React.ComponentProps<"div">;
	containerProps?: React.ComponentProps<"div">;
	branded?: boolean;
	brandedLink?: boolean;
	miniFooter?: boolean;
	inset?: boolean;
} & React.ComponentProps<"div">;

export const ModelCard: React.FC<ModelCardProps> = ({
	children,
	title,
	titleProps = emptyObject,
	containerProps = emptyObject,
	branded = false,
	brandedLink = false,
	miniFooter = false,
	inset = true,
	...props
}) => {
	const { t } = useTranslation();
	const back = use(ModelCardBackContext);
	const session = useOptionalSession();

	const BrandedComponent = brandedLink ? Link : "div";

	return (
		<>
			{branded && (
				<BrandedComponent className="mx-auto mb-8 hidden motion-preset-bounce desktop:block" href={urls.landing}>
					<Logo className="h-20" />
				</BrandedComponent>
			)}
			<div
				{...props}
				className={twMerge(
					"h-fit w-full shrink-0 rounded-2xl desktop:w-full desktop:max-w-lg desktop:shadow-brand-1",
					props.className
				)}
			>
				{title && (
					<div
						data-dark-backdrop
						data-model-card-title
						{...titleProps}
						className={twMerge(
							"relative full-bleed-x w-full bg-brand-gradient px-8 py-7 text-center font-montserrat text-3xl font-extrabold text-white-20 desktop:w-full desktop:rounded-t-2xl desktop:pt-4.5 desktop:pb-4 desktop:text-2xl desktop:android:pt-4.5",
							(inset || back)
							&& "pt-[max(calc(var(--status-bar-inset-top,var(--safe-area-inset-top,0rem))+1rem),1.75rem)] pr-[calc(2rem+var(--top-clearance-right,0rem))] pl-[calc(2rem+var(--top-clearance-left,0rem))] desktop:px-8",
							back && "flex min-h-[max(var(--status-bar-height,0rem),calc(max(calc(var(--status-bar-inset-top,var(--safe-area-inset-top,0rem))+0.25rem),0.75rem)+3.3125rem))] items-center justify-center pt-[max(calc(var(--status-bar-inset-top,var(--safe-area-inset-top,0rem))+0.25rem),0.75rem)] pr-[calc(3rem+var(--top-clearance-right,0rem))] pb-3 pl-[calc(3rem+var(--top-clearance-left,0rem))] text-2xl desktop:block desktop:min-h-0 desktop:px-8",
							titleProps.className
						)}
					>
						{back && (
							<button
								aria-label={t("back")}
								className="absolute top-[max(calc(var(--status-bar-inset-top,var(--safe-area-inset-top,0rem))+0.25rem),0.75rem)] bottom-3 left-[calc(1rem+var(--top-clearance-left,0rem))] flex items-center split:hidden desktop:hidden"
								type="button"
								onClick={back}
							>
								<ChevronLeft className="w-6" />
							</button>
						)}
						{title}
					</div>
				)}
				<div className={twMerge("h-full vision:bg-none desktop:rounded-2xl desktop:bg-brand-gradient desktop:p-1", title && "desktop:rounded-t-none desktop:pt-0")}>
					<div
						{...containerProps}
						className={twMerge(
							"flex size-full flex-col px-[max(2rem,calc((100%-40rem)/2))] py-10 pb-[max(var(--safe-area-inset-bottom,0rem),2.5rem)] dark:bg-transparent dark:text-white-20 vision:bg-transparent vision:text-white-20 native-nav:pb-[max(calc(2.5rem-var(--safe-area-inset-bottom,0rem)),var(--tab-bar-gap,0rem))] desktop:rounded-xl desktop:bg-white-20 desktop:px-16 desktop:pb-10 desktop:shadow-brand-inset dark:desktop:bg-black-70",
							containerProps.className
						)}
					>
						{children}
					</div>
				</div>
			</div>
			{miniFooter && (
				<footer className="mt-auto mb-[max(calc(var(--safe-area-inset-bottom,0rem)+1.5rem),2rem)] flex flex-col items-center gap-2 px-8 desktop:mt-8 desktop:mb-0">
					<div className="flex flex-wrap items-center justify-center gap-x-4 gap-y-2">
						<InlineLanguageSelect />
						<InlineThemeSelect />
						<SupportButton className="flex items-center gap-0.5em whitespace-nowrap">
							<Info className="inline-block size-em" />
							{" "}
							{t("need_help")}
						</SupportButton>
						{session?.sudoer_id && (
							<InlineButton className="flex items-center gap-0.5em whitespace-nowrap" onClick={revokeImpersonate}>
								<VenetianMask className="inline-block size-em" />
								{" "}
								{t("unsudo")}
							</InlineButton>
						)}
					</div>
					<InlineLink
						className="text-sm opacity-75"
						highlight={false}
						href={urls.debugger}
					>
						{version}
					</InlineLink>
				</footer>
			)}
		</>
	);
};
