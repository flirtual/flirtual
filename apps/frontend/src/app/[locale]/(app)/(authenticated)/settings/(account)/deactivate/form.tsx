import { useMutation } from "@tanstack/react-query";
import { useTranslation } from "react-i18next";

import {
	Form,
	FormAlternativeActionLink,
	FormButton
} from "~/components/forms";
import { ModelCard } from "~/components/model-card";
import { deactivateUserMutation } from "~/generated/api/@tanstack/react-query.gen";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { invalidate, sessionKey } from "~/query";
import { throwRedirect } from "~/redirect";
import { urls } from "~/urls";

export const DeactivationForm: React.FC = () => {
	const { user } = useSession();

	const { t } = useTranslation();

	const toasts = useToast();
	const { mutateAsync: deactivateUser } = useMutation(deactivateUserMutation());

	if (user.deactivatedAt)
		throwRedirect(urls.settings.reactivateAccount);

	return (
		<ModelCard
			className="shrink desktop:w-full desktop:max-w-2xl"
			inset={false}
			title={t("deactivate_account")}
		>
			<Form
				className="flex flex-col gap-8"
				fields={{}}
				requireChange={false}
				onSubmit={async () => {
					await deactivateUser({ path: { id: user.id } });
					await invalidate({ queryKey: sessionKey() });

					toasts.add(t("deactivated_account"));
				}}
			>
				{() => (
					<>
						<span>
							{t("deactivate_description")}
						</span>
						<div className="flex flex-col gap-4">
							<FormButton>
								{t("deactivate_account")}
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
