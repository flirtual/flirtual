import { useMutation } from "@tanstack/react-query";
import { Gift } from "lucide-react";
import type { FC } from "react";

import { grantPromotionalPremiumMutation, revokePromotionalPremiumMutation } from "@flirtual/api-client/react-query";
import type { Session, User } from "~/api/user";
import { DropdownMenuItem } from "~/components/dropdown";
import { useOptionalSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useActiveEntitlements, userEntitlementsOptions } from "~/hooks/use-user";
import { invalidate, sessionKey, userKey } from "~/query";

export const PromotionalPremiumAction: FC<{ user: User }> = ({ user }) => {
	const session = useOptionalSession();

	if (!session || !session.user.tags?.includes("admin")) return null;

	return <PromotionalPremiumButton session={session} user={user} />;
};

const PromotionalPremiumButton: FC<{ session: Session; user: User }> = ({ session, user }) => {
	const toasts = useToast();
	const grant = useMutation(grantPromotionalPremiumMutation());
	const revoke = useMutation(revokePromotionalPremiumMutation());
	const entitlements = useActiveEntitlements(user.id);

	const hasPromotional = !!entitlements?.some(
		(entitlement) => entitlement.plan_id === "promotional"
	);

	const hasOtherActiveSubscription = !!entitlements?.some(
		(entitlement) => entitlement.plan_id !== "promotional"
	);

	return (
		<DropdownMenuItem asChild disabled={!entitlements || hasOtherActiveSubscription}>
			<button
				className="w-full gap-2"
				type="button"
				onClick={async () => {
					try {
						await (hasPromotional ? revoke : grant).mutateAsync({
							path: { user_id: user.id }
						});
					}
					catch (reason) {
						await toasts.addError(reason);
						return;
					}

					await invalidate({ queryKey: userKey(user.id) });
					await invalidate({ queryKey: userEntitlementsOptions(user.id).queryKey });
					if (user.id === session.user.id)
						await invalidate({ queryKey: sessionKey() });

					toasts.add(
						hasPromotional
							? "Revoked Promotional Premium"
							: "Granted Promotional Premium"
					);
				}}
			>
				<Gift className="size-5" />
				{hasPromotional
					? "Revoke Promotional Premium"
					: "Grant Promotional Premium"}
			</button>
		</DropdownMenuItem>
	);
};
