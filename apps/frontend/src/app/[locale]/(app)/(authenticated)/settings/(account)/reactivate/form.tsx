import { useMutation } from "@tanstack/react-query";
import { useTranslation } from "react-i18next";

import { premium } from "~/api/user";
import { Button } from "~/components/button";
import {
	Form,
	FormAlternativeActionLink,
	FormButton
} from "~/components/forms";
import { ModelCard } from "~/components/model-card";
import { reactivateUserMutation } from "~/generated/api/@tanstack/react-query.gen";
import { usePurchase } from "~/hooks/use-purchase";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { invalidate, sessionKey } from "~/query";
import { throwRedirect } from "~/redirect";
import { urls } from "~/urls";

export const ReactivationForm: React.FC = () => {
	const { user } = useSession();
	const { purchase } = usePurchase();

	const { t } = useTranslation();

	const toasts = useToast();
	const { mutateAsync: reactivateUser } = useMutation(reactivateUserMutation());

	if (!user.deactivatedAt)
		throwRedirect(urls.settings.deactivateAccount);

	return (
		<ModelCard
			className="shrink desktop:w-full desktop:max-w-2xl"
			inset={false}
			title={t("reactivate_account")}
		>
			<Form
				className="flex flex-col gap-8"
				fields={{}}
				requireChange={false}
				onSubmit={async () => {
					await reactivateUser({ path: { id: user.id } });
					await invalidate({ queryKey: sessionKey() });

					toasts.add(t("reactivated_account"));
				}}
			>
				{() => (
					<>
						{premium(user) && (
							<div className="mb-8 flex flex-col items-start gap-2">
								<p>
									⚠️
									{" "}
									{t("deactivated_premium_notice")}
								</p>
								<Button
									kind="secondary"
									size="sm"
									onClick={() => purchase().catch(toasts.addError)}
								>
									{t("manage_subscription")}
								</Button>
							</div>
						)}
						<span>
							{t("reactivate_description")}
						</span>
						<div className="flex flex-col gap-4">
							<FormButton>
								{t("reactivate_account")}
							</FormButton>
							<FormAlternativeActionLink href={urls.settings.deleteAccount}>
								{t("delete_account_instead")}
							</FormAlternativeActionLink>
						</div>
					</>
				)}
			</Form>
		</ModelCard>
	);
};
