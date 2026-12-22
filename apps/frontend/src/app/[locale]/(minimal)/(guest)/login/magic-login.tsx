import { Loader2 } from "lucide-react";
import { useEffect } from "react";
import { useTranslation } from "react-i18next";

import { apiErrorCode, redeemMagicLink } from "@flirtual/api-client";
import { apiErrorText } from "~/api/error-text";
import { useToast } from "~/hooks/use-toast";
import { useNavigate } from "~/i18n";
import { invalidate, sessionKey, useMutation } from "~/query";

import { next } from "./form";

export const MagicLogin: React.FC<{ token: string; onInvalid: () => void }> = ({ token, onInvalid }) => {
	const { t } = useTranslation();
	const toasts = useToast();
	const navigate = useNavigate();

	const { mutate: magicLogin } = useMutation({
		mutationKey: ["magic-login", token],
		mutationFn: () => redeemMagicLink({ body: { token } }),
		onSuccess: async () => {
			await invalidate({ refetchType: "none" });
			await invalidate({ queryKey: sessionKey() });
			await navigate(next());
		},
		onError: (reason) => {
			// An expired or used link goes to the regular login without a word.
			if (apiErrorCode(reason) !== "invalid_token") {
				const text = apiErrorText(t, reason);
				if (text) toasts.addError(text);
			}
			onInvalid();
		}
	});

	useEffect(() => {
		magicLogin();
	}, [magicLogin]);

	return (
		<div className="flex flex-col items-center justify-center gap-4 py-8">
			<Loader2 className="size-8 animate-spin" />
			<span className="text-black-50 dark:text-white-50">{t("logging_in")}</span>
		</div>
	);
};
