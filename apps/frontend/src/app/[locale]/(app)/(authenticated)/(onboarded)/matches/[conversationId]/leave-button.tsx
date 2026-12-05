import { Trash2 } from "lucide-react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";

import { Conversation } from "~/api/conversations";
import { talkjsAppId } from "~/const";
import { leaveConversationMutation } from "~/generated/api/@tanstack/react-query.gen";
import { invalidateMatch } from "~/hooks/use-queue";
import { useToast } from "~/hooks/use-toast";
import { useNavigate } from "~/i18n";
import { useMutation } from "~/query";
import { urls } from "~/urls";

export interface LeaveButtonProps {
	conversationId: string;
	userId: string;
}

export const LeaveButton: FC<LeaveButtonProps> = (props) => {
	const { conversationId, userId } = props;
	const navigate = useNavigate();
	const toasts = useToast();
	const { t } = useTranslation();
	const { mutateAsync: leaveChat } = useMutation(leaveConversationMutation());

	return (
		<button
			className="-m-3 mr-0 p-4 text-white-20 outline-hidden transition-opacity hover:opacity-80 focus:opacity-80"
			type="button"
			onClick={async () => {
				const request: Promise<unknown> = talkjsAppId
					? Conversation.leave(conversationId)
					: leaveChat({ path: { id: conversationId } });
				await request.catch(toasts.addError);

				await invalidateMatch(userId);
				await navigate(urls.conversations.list());
			}}
		>
			<Trash2 className="size-6.5" />
			<span className="sr-only">{t("remove")}</span>
		</button>
	);
};
