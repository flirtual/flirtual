import { ChevronRight } from "lucide-react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";
import { withSuspense } from "with-suspense";

import { HeartIcon } from "~/components/icons/gradient/heart";
import { PeaceIcon } from "~/components/icons/gradient/peace";
import { Image } from "~/components/image";
import { Link } from "~/components/link";
import { useLikesYouSummary } from "~/hooks/use-likes-you";
import { useSession } from "~/hooks/use-session";
import { urls } from "~/urls";

export interface LikesYouButtonProps {
	className?: string;
}

export const LikesYouButton: FC<LikesYouButtonProps> = withSuspense(({ className }) => {
	const { t } = useTranslation();

	const { user } = useSession();
	const { love, friend, thumbnails } = useLikesYouSummary();

	if (love === 0 && friend === 0) return null;

	return (
		<Link
			className={twMerge(
				"flex min-h-19 w-full shrink-0 items-center gap-3 bg-linear-to-r from-theme-1/25 to-theme-2/25 px-4 py-3 outline-none focus-visible:ring-2 focus-visible:ring-theme-1 focus-visible:ring-inset",
				className
			)}
			href={user.premium ? urls.likes : urls.subscription.default}
		>
			{thumbnails && thumbnails.length > 0 && (
				<div className="flex shrink-0 -space-x-3.5">
					{thumbnails.map((thumbnail) => (
						<Image
							key={thumbnail}
							alt={t("likes_preview_alt")}
							className="size-12 rounded-full object-cover not-last:mask-[radial-gradient(circle_at_3.625rem_50%,transparent_1.625rem,black_1.65625rem)]"
							draggable={false}
							height={48}
							src={thumbnail}
							width={48}
						/>
					))}
				</div>
			)}
			<div className="flex min-w-0 grow flex-col">
				<span className="font-montserrat leading-5.5 font-semibold text-balance">
					{t(user.premium ? "likes_you" : "see_who_likes_you")}
				</span>
				<span data-mask className="flex items-center gap-3 text-sm leading-5 font-bold">
					{love > 0 && (
						<span className="flex items-center gap-1">
							{love > 99 ? "99+" : love}
							<HeartIcon className="h-4" />
						</span>
					)}
					{friend > 0 && (
						<span className="flex items-center gap-1">
							{friend > 99 ? "99+" : friend}
							<PeaceIcon className="-mx-[0.175rem] h-4" />
						</span>
					)}
				</span>
			</div>
			<ChevronRight className="size-5 shrink-0" />
		</Link>
	);
}, {
	fallback: ({ className }) => (
		<div className={twMerge("h-19 w-full shrink-0 animate-pulse bg-linear-to-r from-theme-1/25 to-theme-2/25", className)} />
	)
});
