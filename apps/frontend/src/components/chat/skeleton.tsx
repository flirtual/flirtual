import { ImagePlay, SendHorizontal, Smile } from "lucide-react";
import type { FC } from "react";
import { twMerge } from "tailwind-merge";

import { klipyAppKey } from "~/const";
import { usePreferences } from "~/hooks/use-preferences";

import { composerPadding, iconButton, input, inputHeight, lineHeight } from "./composer-styles";

export const ComposerSkeleton: FC = () => (
	<div aria-hidden inert className={composerPadding}>
		<div className="flex w-full items-center gap-1">
			<div className="relative w-full grow">
				<div className={twMerge(input, inputHeight)} />
				<div className="absolute inset-y-0 right-2 flex items-center">
					{klipyAppKey && <span className={iconButton}><ImagePlay /></span>}
					<span className={iconButton}><Smile /></span>
				</div>
			</div>
			<span className={twMerge(iconButton, "opacity-60")}><SendHorizontal className="fill-current" /></span>
		</div>
	</div>
);

const messages = [
	{ width: "w-3/5" },
	{ width: "w-2/5", mine: true },
	{ width: "w-1/2" },
	{ width: "w-3/5", mine: true },
	{ width: "w-1/3", mine: true, follows: true }
];

export interface SkeletonProps {
	/** Holds it back a moment, for a chat that mostly opens before it would be seen. */
	late?: boolean;
}

export const MessagesSkeleton: FC<SkeletonProps> = ({ late }) => (
	<div aria-hidden className={twMerge("flex min-h-0 grow flex-col", late && "transition-opacity delay-300 duration-150 starting:opacity-0")}>
		<div className="flex min-h-0 grow animate-pulse flex-col justify-end overflow-hidden px-[18px] py-[10px]">
			{messages.map(({ width, mine, follows }, index) => (
				<div
					// eslint-disable-next-line react/no-array-index-key
					key={index}
					className={twMerge("flex shrink-0 items-start gap-4", mine && "flex-row-reverse", follows ? "mt-2" : "mt-6")}
				>
					<div className={twMerge("size-10 shrink-0 rounded-full bg-white-40 dark:bg-black-60 vision:bg-white-30/70", follows && "invisible")} />
					<div className={twMerge("h-[calc(1lh+1.5rem)] rounded-2xl bg-white-40 dark:bg-black-60 vision:bg-white-30/70", width)} />
				</div>
			))}
		</div>
	</div>
);

export const ChatSkeleton: FC<SkeletonProps> = ({ late }) => {
	const [fontSize] = usePreferences<number>("font_size", 16);

	return (
		<div className="flex size-full flex-col" style={{ fontSize, lineHeight }}>
			<MessagesSkeleton late={late} />
			<ComposerSkeleton />
		</div>
	);
};
