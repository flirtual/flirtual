import { useMutation } from "@tanstack/react-query";
import { Gift } from "lucide-react";
import type { FC } from "react";

import { activeEntitlements } from "~/api/user";
import type { User } from "~/api/user";
import { DropdownMenuItem } from "~/components/dropdown";
import { grantPromotionalPremiumMutation, revokePromotionalPremiumMutation } from "~/generated/api/@tanstack/react-query.gen";
import { useOptionalSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { invalidate, sessionKey, userKey } from "~/query";

export const PromotionalPremiumAction: FC<{ user: User }> = ({ user }) => {
	const session = useOptionalSession();
	const toasts = useToast();
	const grant = useMutation(grantPromotionalPremiumMutation());
	const revoke = useMutation(revokePromotionalPremiumMutation());

	if (!session || !session.user.tags?.includes("admin")) return null;

	const entitlements = activeEntitlements(user);

	const hasPromotional = entitlements.some(
		(entitlement) => entitlement.plan.id === "promotional"
	);

	const hasOtherActiveSubscription = entitlements.some(
		(entitlement) => entitlement.plan.id !== "promotional"
	);

	return (
		<DropdownMenuItem asChild disabled={hasOtherActiveSubscription}>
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
