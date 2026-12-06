import { Clipboard } from "@capacitor/clipboard";
import { captureEvent } from "@sentry/react-router";
import { Copy } from "lucide-react";
import { useCallback, useMemo, useState } from "react";
import { useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";

import { Button } from "~/components/button";
import { TranslationPreviewSelect } from "~/components/translation-preview-select";
import { commitId, production } from "~/const";
import { useDevice } from "~/hooks/use-device";
import { logout, useOptionalSession } from "~/hooks/use-session";
import { useLocale } from "~/i18n";
import { evictQueries, invalidate } from "~/query";

export const DebugInfo: React.FC = () => {
	const { t } = useTranslation();

	const device = useDevice();
	const [locale] = useLocale();

	const [seeMore, setSeeMore] = useState(false);
	const session = useOptionalSession();

	const eventId = useMemo(() => captureEvent({ message: "Debug info" }), []);

	const data = useMemo(() => JSON.stringify({
		at: new Date().toISOString(),
		eventId,
		production,
		sha: commitId,
		locale,
		user: session?.user.id || null,
		sudoerId: session?.sudoer_id,
		device
	}), [eventId, device, locale, session?.sudoer_id, session?.user.id]);

	const copy = useCallback(() => Clipboard.write({ string: `\`\`\`json\n${data}\n\`\`\`` }), [data]);

	return (
		<>
			<p>{t("debug_information_description")}</p>
			<Button
				Icon={Copy}
				onClick={copy}
			>
				{t("copy")}
			</Button>
			<code
				className={twMerge("cursor-pointer overflow-auto text-left text-xs break-all whitespace-pre-wrap opacity-75 select-none", !seeMore && "line-clamp-3")}
				onClick={() => {
					setSeeMore(!seeMore);
					copy();
				}}
			>
				{data}
			</code>
			<div className="grid grid-cols-3 gap-2">
				<span className="col-span-3 font-semibold">App</span>
				<Button
					className="bg-red-500"
					size="xs"
					onClick={() => window.location.reload()}
				>
					Reload
				</Button>
				<Button
					className="bg-red-500"
					size="xs"
					onClick={() => logout()}
				>
					Logout
				</Button>
				<span className="col-span-3 font-semibold">Cache</span>
				<Button
					className="bg-red-500"
					size="xs"
					onClick={async () => {
						await evictQueries();
						await invalidate();
					}}
				>
					Clear
				</Button>
				<Button
					className="bg-red-500"
					size="xs"
					onClick={() => invalidate()}
				>
					Invalidate
				</Button>
				<span className="col-span-3 mt-2 font-semibold">Translation previews</span>
				<TranslationPreviewSelect className="col-span-3" />
			</div>
		</>
	);
};
