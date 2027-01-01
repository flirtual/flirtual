import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { withSuspense } from "with-suspense";

import type { LikesAndPasses } from "@flirtual/api-client";
import { HeartIcon } from "~/components/icons/gradient/heart";
import { PeaceIcon } from "~/components/icons/gradient/peace";
import { Link } from "~/components/link";
import { CountryPill } from "~/components/profile/pill/country";
import { GenderPills } from "~/components/profile/pill/genders";
import { Pill } from "~/components/profile/pill/pill";
import { UserAvatar } from "~/components/user-avatar";
import { useUser } from "~/hooks/use-user";
import { useLocale } from "~/i18n";
import type { LikesYouFilters } from "~/matchmaking";
import { hrefWithQuery } from "~/urls";

export interface LikeListItemProps extends LikesAndPasses {
	filters?: LikesYouFilters;
}

export const LikeListItem: FC<LikeListItemProps> = withSuspense(({ kind, profile_id: userId, filters }) => {
	const user = useUser(userId);
	const { t } = useTranslation();
	const [locale] = useLocale();

	if (!user) return null;

	const Icon = kind === "love" ? HeartIcon : PeaceIcon;

	const href = hrefWithQuery("/:locale/likes", {
		params: {
			locale
		},
		query: {
			...filters?.kind && { kind: filters.kind },
			...filters?.gender && { gender: filters.gender },
			start: user.id
		}
	});

	return (
		<Link
			className="relative w-full text-left desktop:rounded-xl desktop:shadow-brand-1"
			href={href}
		>
			<div className="flex items-center bg-white-30 dark:bg-black-60 vision:bg-white-10/50 desktop:rounded-xl">
				<UserAvatar
					data-sensitive
					className="my-2 mr-0 ml-2 size-18 shrink-0 rounded-lg desktop:m-0 desktop:size-20 desktop:rounded-none desktop:rounded-l-xl"
					height={80}
					user={user}
					variant="thumb"
					width={80}
				/>
				<div className="flex w-1 grow flex-col justify-center gap-1 px-4">
					<span data-sensitive className="truncate font-montserrat text-lg leading-tight font-semibold">
						{user.profile.display_name || t("unnamed_user")}
					</span>
					<div className="flex items-center justify-between gap-4">
						<div className="flex flex-wrap gap-2">
							{user.age && (
								<Pill data-sensitive small className="h-8 bg-white-20 dark:bg-black-40 vision:bg-white-30/70">
									{user.age}
								</Pill>
							)}
							<GenderPills
								simple
								small
								className="h-8 bg-white-20 dark:bg-black-40 vision:bg-white-30/70"
								ids={user.profile.genders || []}
							/>
							{user.profile.country && (
								<CountryPill id={user.profile.country} flagOnly className="bg-white-20 dark:bg-black-40" />
							)}
						</div>
					</div>
				</div>
				<Icon className="mr-6 ml-4 inline h-7 shrink-0" />
			</div>
		</Link>
	);
}, {
	fallback: (
		<div className="relative rounded-xl shadow-brand-1">
			<div className="flex rounded-xl bg-white-30 dark:bg-black-60 vision:bg-white-10/50">
				<div className="size-20 shrink-0 animate-pulse rounded-l-xl bg-white-20 dark:bg-black-50 vision:bg-white-20/50" />
				<div className="flex w-1 grow flex-col gap-1 p-4">
					<div className="flex justify-between gap-4">
						<span className="h-5 w-1/2 animate-pulse rounded-sm bg-white-20 dark:bg-black-50 vision:bg-white-20/50" />
						<span className="size-5 animate-pulse rounded-sm bg-white-20 dark:bg-black-50 vision:bg-white-20/50" />
					</div>
					<div className="flex items-baseline justify-between gap-4">
						<span className="h-5 w-full animate-pulse rounded-sm bg-white-20 dark:bg-black-50 vision:bg-white-20/50" />
					</div>
				</div>
			</div>
		</div>
	)
});
