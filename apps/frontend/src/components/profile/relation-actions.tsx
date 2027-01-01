import { useTranslation } from "react-i18next";
import { useLocation } from "react-router";

import { unmatchUser } from "@flirtual/api-client";
import { SensitiveText } from "~/components/sensitive-text";
import { unmatched } from "~/hooks/use-queue";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useRelationship, useUser } from "~/hooks/use-user";
import { useNavigate } from "~/i18n";
import { urls } from "~/urls";

import { Button, ButtonLink } from "../button";
import { HeartIcon } from "../icons/gradient/heart";
import { PeaceIcon } from "../icons/gradient/peace";

export const RelationActions: React.FC<{ userId: string; direct: boolean }> = ({
	userId,
	direct
}) => {
	const user = useUser(userId);
	const relationship = useRelationship(userId);
	const location = useLocation();
	const navigate = useNavigate();
	const { user: current } = useSession();

	const { t } = useTranslation();
	const toasts = useToast();

	if (!user || !relationship) return null;

	if (relationship.matched && relationship.conversation_id)
		return (
			<div className="flex gap-4">
				<ButtonLink
					className="w-full shrink text-theme-overlay"
					href={urls.conversations.of(relationship.conversation_id)}
					size="sm"
					onClick={(event) => {
						// Opened from this conversation, so return to it rather than opening it again.
						if ((location.state as { conversationId?: string } | null)?.conversationId !== relationship.conversation_id) return;
						event.preventDefault();
						void navigate(-1);
					}}
				>
					{t("message")}
				</ButtonLink>
				<Button
					className="w-fit"
					kind="secondary"
					size="sm"
					type="button"
					onClick={async () => {
						await unmatchUser({ path: { user_id: user.id } })
							.then(() => toasts.add({
								children: <SensitiveText i18nKey="unmatched_name" sensitive={{ name: user.profile.display_name || t("unnamed_user") }} />,
								value: t("unmatched_name", { name: user.profile.display_name || t("unnamed_user") })
							}))
							.catch(toasts.addError);

						await unmatched(user.id);
					}}
				>
					{t("unmatch")}
				</Button>
			</div>
		);

	if (direct && relationship.type && relationship.kind)
		return (
			<div className="flex w-full items-center justify-between gap-4 rounded-xl bg-brand-gradient px-4 py-2 shadow-brand-1">
				<span className="text-xl wrap-anywhere text-theme-overlay">
					<SensitiveText
						values={{
							status:
								relationship.type === "like"
									? relationship.kind === "love"
										? "liked"
										: "homied"
									: "passed"
						}}
						i18nKey="you_responded_to_profile"
						sensitive={{ name: user.profile.display_name || t("unnamed_user") }}
					/>
				</span>
				<Button
					className="shrink-0"
					kind="secondary"
					size="sm"
					onClick={async () => {
						await unmatchUser({ path: { user_id: user.id } }).catch(toasts.addError);
						await unmatched(user.id);
					}}
				>
					{t("undo")}
				</Button>
			</div>
		);

	if (relationship.liked_me && current && !!current.premium) {
		const Icon = relationship.liked_me === "love" ? HeartIcon : PeaceIcon;

		return (
			<div className="flex items-center gap-2.5 rounded-xl bg-brand-gradient px-4 py-2 shadow-brand-1">
				<Icon className="size-6 shrink-0 text-theme-overlay" gradient={false} />
				<span className="text-xl wrap-anywhere text-theme-overlay">
					<SensitiveText
						i18nKey="profile_responded_to_you"
						sensitive={{ name: user.profile.display_name || t("unnamed_user") }}
						values={{ status: relationship.liked_me === "love" ? "liked" : "homied" }}
					/>
				</span>
			</div>
		);
	}

	return null;
};
