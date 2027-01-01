import { Trans, useTranslation } from "react-i18next";

import type { User } from "~/api/user";
import { escapeHtml } from "~/utilities";

import { ModelCard } from "../model-card";
import { BlockedActions } from "./blocked-actions";

export const BlockedProfile: React.FC<{ user: User }> = ({ user }) => {
	const { t } = useTranslation();

	return (
		<ModelCard
			containerProps={{
				className: "gap-8"
			}}
			title={t("account_blocked")}
		>
			<span>
				<Trans
					shouldUnescape
					components={{
						highlight: <span data-sensitive className="font-semibold" />
					}}
					i18nKey="blocked_profile_notice"
					values={{ name: escapeHtml(user.profile.display_name || t("unnamed_user")) }}
				/>
			</span>
			<BlockedActions user={user} />
		</ModelCard>
	);
};
