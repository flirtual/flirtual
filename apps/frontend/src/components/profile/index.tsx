import { Copy } from "lucide-react";
import type { ComponentProps, FC } from "react";
import { Trans, useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";
import { withSuspense } from "with-suspense";

import { profileColors } from "~/colors";
import { Html } from "~/components/html";
import { SensitiveText } from "~/components/sensitive-text";
import { countriesOptions, gamesOptions, gendersOptions, interestsOptions, kinksOptions, languagesOptions, platformsOptions, promptsOptions, relationshipsOptions, reportReasonsOptions, sexualitiesOptions } from "~/data";
import { timezones, vrTags } from "~/features";
import { usePreferences } from "~/hooks/use-preferences";
import { useSession } from "~/hooks/use-session";
import { useRelationship, useUser } from "~/hooks/use-user";
import { collapseBlankLines } from "~/html";
import { i18n } from "~/i18n";
import { preload, relationshipFetcher, relationshipKey, userFetcher, userKey } from "~/query";
import { urls } from "~/urls";
import { escapeHtml } from "~/utilities";

import { CopyClick } from "../copy-click";
import { DiscordIcon, MetaIcon, VRChatOutlineIcon } from "../icons";
import { InlineLink } from "../inline-link";
import { ProfileActionBar } from "./action-bar";
import { ActivityIndicator } from "./activity-indicator";
import { BlockedProfile } from "./blocked";
import { Distance } from "./distance";
import { PersonalActions } from "./personal-actions";
import { PillCollection } from "./pill/collection";
import { CountryPill } from "./pill/country";
import { GenderPills } from "./pill/genders";
import { ProfileImageDisplay } from "./profile-image-display";
import { ProfilePrompts } from "./prompts";
import { RelationActions } from "./relation-actions";
import { ProfileSkeleton } from "./skeleton";
import { TimeDiff } from "./time-diff";
import { ProfileVerificationBadge } from "./verification-badge";

export async function preloadProfileData() {
	const locale = i18n.language;

	await Promise.all([
		preload(countriesOptions({ locale })),
		preload(gamesOptions({ locale })),
		preload(gendersOptions({ locale })),
		preload(interestsOptions({ locale })),
		preload(kinksOptions({ locale })),
		preload(languagesOptions({ locale })),
		preload(platformsOptions({ locale })),
		preload(promptsOptions({ locale })),
		preload(relationshipsOptions({ locale })),
		preload(reportReasonsOptions({ locale })),
		preload(sexualitiesOptions({ locale }))
	]);
}

export async function preloadProfile(userId: string) {
	await Promise.all([
		preload({ queryKey: userKey(userId), queryFn: userFetcher }),
		preload({ queryKey: relationshipKey(userId), queryFn: relationshipFetcher }),
		preloadProfileData()
	]);
}

export type ProfileProps = {
	userId: string;
	direct?: boolean;
	hideModeratorInfo?: boolean;
} & ComponentProps<"div">;

const CopyUsername: FC<{ value: string }> = ({ value }) => {
	const { t } = useTranslation();

	return (
		<CopyClick value={value}>
			<button
				className="shrink-0 rounded-sm opacity-60 focusable hocus:opacity-100"
				type="button"
			>
				<Copy className="size-4" />
				<span className="sr-only">{t("copy")}</span>
			</button>
		</CopyClick>
	);
};

export const Profile = withSuspense(({
	userId,
	direct = false,
	hideModeratorInfo = false,
	className,
	id,
	...elementProps
}: ProfileProps) => {
	const { user: me } = useSession();

	const user = useUser(userId);
	const relationship = useRelationship(userId);

	const { t } = useTranslation();

	const [moderatorInfoVisible] = usePreferences(
		"profile-moderator-info-visible",
		false
	);

	if (!user) return null;

	if (relationship?.blocked) return <BlockedProfile user={user} />;
	const myProfile = me.id === user.id;

	const discordConnection = user.connections?.find(
		(connection) => connection.type === "discord"
	);

	const metaConnection = user.connections?.find(
		(connection) => connection.type === "meta"
	);

	const discordName = discordConnection?.display_name || user.profile.discord;

	return (
		<div
			id={id}
			style={
				user.profile.color_1 && user.profile.color_2
					? profileColors(user.profile.color_1, user.profile.color_2)
					: {}
			}
			data-profile-colors={user.profile.color_1 && user.profile.color_2 ? "" : undefined}
			{...elementProps}
			className={twMerge(
				"-mr-(--content-inset-right,0rem) -ml-(--content-inset-left,0rem) flex w-[calc(100%+var(--content-inset-left,0rem)+var(--content-inset-right,0rem))] vision:bg-none desktop:mx-0 desktop:w-full desktop:max-w-lg desktop:rounded-3xl desktop:bg-brand-gradient desktop:p-1 desktop:shadow-brand-1",
				className
			)}
		>
			<div className="flex w-full flex-col overflow-hidden bg-transparent text-black-70 dark:text-white-20 desktop:rounded-2.5xl desktop:bg-white-20 desktop:shadow-brand-inset dark:desktop:bg-black-70">
				<ProfileImageDisplay
					current={id !== "next-profile"}
					user={user}
				>
					<div className="absolute bottom-0 flex w-full flex-col gap-2 p-8 pr-[calc(2rem+var(--content-inset-right,0rem))] pl-[calc(2rem+var(--content-inset-left,0rem))] text-white-10 desktop:px-8">
						<div className="pointer-events-auto flex w-fit items-baseline gap-4 font-montserrat">
							<span
								data-sensitive
								className={twMerge(
									"col-span-10 line-clamp-1 shrink text-4xl font-bold break-all text-shadow-brand",
									me.tags?.includes("moderator") && "select-text"
								)}
							>
								{user.profile.display_name || t("unnamed_user")}
								{" "}
							</span>
							{user.age && (
								<div className="col-span-2 flex h-fit shrink-0 items-center gap-2">
									<span data-sensitive className="text-3xl leading-none text-shadow-brand">
										{user.age}
									</span>
									{user.tags?.includes("verified") && (
										<ProfileVerificationBadge
											tooltip={t("age_verified")}
										/>
									)}
								</div>
							)}
						</div>
						<div className="flex flex-wrap items-center gap-2 font-montserrat ">
							<GenderPills
								className="bg-white-30/70! dark:bg-black-60/70!"
								ids={user.profile.genders ?? []}
							/>
							{user.profile.country && (
								<CountryPill
									id={user.profile.country}
									className="bg-white-30/70! dark:bg-black-60/70!"
								/>
							)}
						</div>
						{!myProfile && (
							<div className="flex gap-4">
								{user.active_at && (
									<ActivityIndicator lastActiveAt={new Date(user.active_at)} />
								)}
								{relationship?.distance != null && (
									<Distance distance={relationship.distance} />
								)}
								{timezones && relationship?.time_diff != null && (
									<TimeDiff
										diff={relationship.time_diff}
										displayName={user.profile.display_name || t("unnamed_user")}
									/>
								)}
							</div>
						)}
					</div>
				</ProfileImageDisplay>
				<div className="h-1 shrink-0 bg-brand-gradient desktop:hidden" />
				<div className="flex h-full grow flex-col gap-6 p-8 pr-[calc(2rem+var(--content-inset-right,0rem))] pl-[calc(2rem+var(--content-inset-left,0rem))] wrap-break-word desktop:px-8">
					{myProfile && <PersonalActions user={user} />}
					<RelationActions direct={direct} userId={user.id} />
					{(((me.tags?.includes("admin") || me.tags?.includes("moderator")) && moderatorInfoVisible)
						|| relationship?.matched
						|| myProfile)
					&& (discordName
						|| user.profile.vrchat_name
						|| metaConnection)
					&& (
						<div className="flex flex-col gap-2 vision:text-white-20">
							{discordName && (
								<div className="flex items-center gap-2">
									<DiscordIcon className="size-6 shrink-0" />
									<Trans
										shouldUnescape
										components={{
											copy: discordConnection
												? (
														<InlineLink
															data-sensitive
															className="underline"
															highlight={false}
															href={me.status === "visible" ? discordConnection.url ?? null : null}
														/>
													)
												: <span data-sensitive />
										}}
										i18nKey="discord_username"
										values={{ name: escapeHtml(discordName) }}
									/>
									{me.status === "visible" && <CopyUsername value={discordName} />}
									{discordConnection && (
										<ProfileVerificationBadge
											tooltip={t("discord_verified")}
										/>
									)}
								</div>
							)}
							{user.profile.vrchat_name && (() => {
								const name = user.profile.vrchat_name;
								const url = user.profile.vrchat
									? urls.vrchatProfile(user.profile.vrchat)
									: urls.vrchatSearch(name);

								return (
									<div className="flex items-center gap-2">
										<VRChatOutlineIcon className="size-6 shrink-0 text-black-90" />
										<Trans
											shouldUnescape
											components={{
												copy: (
													<InlineLink
														data-sensitive
														className="underline"
														highlight={false}
														href={url}
													/>
												)
											}}
											i18nKey="vrchat_username"
											values={{ name: escapeHtml(name) }}
										/>
										{me.status === "visible" && <CopyUsername value={name} />}
									</div>
								);
							})()}
							{metaConnection?.display_name && (
								<div className="flex items-center gap-2">
									<MetaIcon className="size-6 shrink-0" />
									<Trans
										shouldUnescape
										components={{
											copy: (
												<InlineLink
													data-sensitive
													className="underline"
													highlight={false}
													href={metaConnection.url ?? null}
												/>
											)
										}}
										i18nKey="meta_username"
										values={{ name: escapeHtml(metaConnection.display_name) }}
									/>
									{me.status === "visible" && <CopyUsername value={metaConnection.display_name} />}
									<ProfileVerificationBadge tooltip={t("meta_verified")} />
								</div>
							)}
						</div>
					)}
					{vrTags && user.profile.new && !myProfile
						? (
								me.profile.new
									? (
											<span className="text-xl italic dark:text-white-20 vision:text-white-20">
												{t("both_new_to_vr")}
											</span>
										)
									: (
											<span className="text-xl italic dark:text-white-20 vision:text-white-20">
												<SensitiveText i18nKey="other_new_to_vr" sensitive={{ name: user.profile.display_name || t("unnamed_user") }} />
											</span>
										)
							)
						: null}
					{user.profile.biography
						? (
								<Html
									className={twMerge(
										"text-xl",
										me.status === "visible" && "select-children"
									)}
								>
									{collapseBlankLines(user.profile.biography)}
								</Html>
							)
						: (
								<p>
									No biography available.
								</p>
							)}
					<ProfilePrompts prompts={user.profile.prompts} />
					<PillCollection user={user} />
				</div>
				<ProfileActionBar hideModeratorInfo={hideModeratorInfo} user={user} />
			</div>
		</div>
	);
}, {
	fallback: <ProfileSkeleton />
});
