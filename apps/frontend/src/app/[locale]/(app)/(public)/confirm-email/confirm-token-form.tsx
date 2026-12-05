import { useEffect } from "react";
import { useTranslation } from "react-i18next";

import { confirmEmail } from "@flirtual/api-client";
import { Loading } from "~/components/loading";
import { useToast } from "~/hooks/use-toast";
import { useNavigate } from "~/i18n";
import { invalidate, sessionKey, useMutation } from "~/query";
import { urls } from "~/urls";

export const ConfirmTokenForm: React.FC<{ token: string }> = ({ token }) => {
	const toasts = useToast();
	const navigate = useNavigate();
	const { t } = useTranslation();

	const { mutateAsync } = useMutation({
		mutationKey: sessionKey(),
		mutationFn: async (token: string) => {
			await confirmEmail({ body: { token } });
		},
		onError: async () => {
			toasts.add({
				type: "error",
				value: t("confirm_email_failed"),
				duration: "short"
			});

			await navigate(urls.confirmEmail());
		},
		onSuccess: async () => {
			toasts.add(t("email_confirmed"));

			// Confirming signs in, perhaps as someone else than before.
			await invalidate({ refetchType: "none" });
			await invalidate({ queryKey: sessionKey() });
			await navigate(urls.discover("dates"));
		}
	});

	useEffect(() => void mutateAsync(token), [mutateAsync, token]);
	return <Loading className="absolute inset-0" />;
};
