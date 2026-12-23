import type { FC } from "react";
import { twMerge } from "tailwind-merge";

import { HeartIcon } from "~/components/icons/gradient/heart";
import { PeaceIcon } from "~/components/icons/gradient/peace";
import type { ProspectKind } from "~/matchmaking";

// Sits in the notch cut out of a photo's corner.
export const KindIcon: FC<{ kind: ProspectKind; className?: string }> = ({ kind, className }) => {
	const Icon = kind === "love" ? HeartIcon : PeaceIcon;

	return (
		<span className={twMerge("absolute flex size-6 items-center justify-center", className)}>
			<Icon className={twMerge("h-3.75", kind === "love" ? "translate-y-[3%]" : "translate-x-[4.5%]")} />
		</span>
	);
};
