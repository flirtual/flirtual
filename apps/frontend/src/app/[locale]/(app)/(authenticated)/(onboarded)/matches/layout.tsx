import { Trans, useTranslation } from "react-i18next";
import { Outlet } from "react-router";

import { ButtonLink } from "~/components/button";
import { InlineLink } from "~/components/inline-link";
import { ModelCard } from "~/components/model-card";
import { homieMode, vrTags } from "~/features";
import { preloadConversations, useConversations } from "~/hooks/use-conversations";
import { preloadLikesYouSummary } from "~/hooks/use-likes-you";
import { urls } from "~/urls";

import { LikesYouButton } from "./likes-you-button";

export const handle = {
	preload: () => Promise.all([
		preloadConversations(),
		preloadLikesYouSummary()
	])
};

export const clientLoader = handle.preload;

export default function ConversationsLayout() {
	const { t } = useTranslation();

	const { data: [firstPage] } = useConversations();
	const { data: conversations } = firstPage || { data: [] };

	if (conversations.length === 0)
		return (
			<ModelCard
				branded
				containerProps={{ className: "flex flex-col gap-4" }}
				title={t("matches")}
			>
				<h1 className="text-2xl font-semibold">{t("no_matches_title")}</h1>
				<p>{homieMode ? t("no_matches_likers") : t("no_matches_likers_without_homie_mode")}</p>
				<p>
					{homieMode
						? vrTags ? t("no_matches_description") : t("no_matches_description_without_vr")
						: vrTags ? t("no_matches_description_without_homie_mode") : t("no_matches_description_without_homie_mode_or_vr")}
				</p>
				<details>
					<summary className="text-pink opacity-75 transition-opacity hover:cursor-pointer hover:opacity-100">
						{t("tips")}
					</summary>
					{urls.socials.discord
						? (
								<Trans
									components={{
										discordLink: <InlineLink href={urls.socials.discord} />
									}}
									i18nKey="no_matches_boost"
								/>
							)
						: t("no_matches_boost_without_discord")}
				</details>
				<div className="flex flex-col gap-2">
					<LikesYouButton className="rounded-xl" />
					<ButtonLink
						href={urls.discover("dates")}
						kind="tertiary"
						size="sm"
					>
						{t("browse_profiles")}
					</ButtonLink>
				</div>
			</ModelCard>
		);

	return <Outlet />;
}

export { Loading as HydrateFallback } from "~/components/loading";
