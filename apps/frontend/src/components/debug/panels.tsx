import { DialRoot } from "dialkit";
import { LogOut, SlidersHorizontal, X } from "lucide-react";
import { useState } from "react";
import type { FC } from "react";
import { twMerge } from "tailwind-merge";

import { NetworkDebugSection } from "~/api/slow-loading/debug-section";
import { SessionDebugPanel } from "~/api/user/debug-panel";
import { AppearanceDebugSection } from "~/app/[locale]/(app)/(authenticated)/settings/(account)/appearance/debug-section";
import { Link } from "~/components/link";
import { commitUrl, version } from "~/const";
import { useDevice } from "~/hooks/use-device";
import { logout, useOptionalSession } from "~/hooks/use-session";
import { useTheme } from "~/hooks/use-theme";
import { LanguageDebugSection } from "~/i18n/debug-section";

import { Section } from "./fields";

import "dialkit/styles.css";
import "./panels.css";

const Information: FC = () => {
	const { id, native, userAgent } = useDevice();

	return (
		<div className="flex flex-col gap-1 px-3 py-2.5 text-xs break-words text-black-60 dark:text-white-40">
			<Link className="w-fit underline select-text" href={commitUrl} target="_blank">{version}</Link>
			<span className="select-text">{userAgent}</span>
			<span className="select-text">{id}</span>
			{native && <span>Native</span>}
		</div>
	);
};

const LogoutButton: FC = () => useOptionalSession() && (
	<button
		className="flex h-10 w-full items-center justify-between border-t border-white-40 px-3 text-sm font-semibold hover:text-theme-2 dark:border-black-50"
		type="button"
		onClick={logout}
	>
		Log out
		<LogOut className="size-4" />
	</button>
);

// The panels every page has; a feature mounts its own with `debugPanel`.
export const DebugPanels: FC = () => {
	const [theme] = useTheme();
	const [open, setOpen] = useState(false);
	const Icon = open ? X : SlidersHorizontal;

	return (
		<>
			<SessionDebugPanel />
			<div className="pointer-events-none fixed bottom-[max(calc(var(--safe-area-inset-bottom,0rem)+4.75rem),5.5rem)] left-[calc(1rem+var(--content-inset-left,0rem))] z-1001 flex flex-col-reverse items-start gap-2 desktop:top-24 desktop:right-[calc(1rem+var(--content-inset-right,0rem))] desktop:bottom-auto desktop:left-auto desktop:flex-col desktop:items-end">
				<button
					aria-expanded={open}
					aria-label="Debug panels"
					className="pointer-events-auto flex size-10 items-center justify-center rounded-full bg-brand-gradient text-white-20 shadow-brand-1 focusable"
					type="button"
					onClick={() => setOpen(!open)}
				>
					<Icon className="size-4.5" />
				</button>
				{/* DialKit's own popover can't be placed by breakpoint, and its opening animation can't be changed. */}
				<div
					className={twMerge(
						"w-75 origin-bottom-left rounded-2xl bg-brand-gradient p-1 shadow-brand-1 transition-[opacity,scale] duration-150 ease-out motion-reduce:transition-none desktop:origin-top-right",
						open ? "pointer-events-auto" : "scale-95 opacity-0"
					)}
					inert={!open}
				>
					<div className="max-h-[calc(100dvh-10.5rem)] overflow-y-auto rounded-xl bg-white-20 font-nunito text-black-80 shadow-brand-inset dark:bg-black-70 dark:text-white-20">
						<Information />
						<AppearanceDebugSection />
						<LanguageDebugSection />
						<NetworkDebugSection />
						<Section className="mb-3 ml-4 border-l-2 border-white-40 p-0 dark:border-black-50" title="Simulate">
							<DialRoot productionEnabled mode="inline" theme={theme} />
						</Section>
						<LogoutButton />
					</div>
				</div>
			</div>
		</>
	);
};
