import { ArrowLeft, MailCheck } from "lucide-react";
import type { FC } from "react";
import { useCallback, useState } from "react";
import { useTranslation } from "react-i18next";

import { knowledgeBase as knowledgeBaseEnabled } from "~/brand";
import { useBackButton } from "~/hooks/use-back-button";
import { useNavigate } from "~/i18n";

import { Button } from "../button";
import { DialogBody, DialogHeader, DialogTitle } from "../dialog/dialog";
import { DrawerOrDialog } from "../drawer-or-dialog";
import { SupportArticles, SupportArticleView } from "./articles";
import { SupportContactForm } from "./contact-form";
import type { SupportGroup } from "./contact-form";

export interface SupportOptions {
	title?: string;
	confirmation?: string;
	knowledgeBase?: boolean;
	group?: SupportGroup;
}

type View
	= | { type: "article"; id: number }
		| { type: "articles" }
		| { type: "contact" }
		| { type: "sent"; email: string };

export const SupportDialog: FC<{ onClose: () => void } & SupportOptions> = ({
	title,
	confirmation,
	knowledgeBase = true,
	group,
	onClose
}) => {
	const { t } = useTranslation();
	const navigate = useNavigate();

	const [history, setHistory] = useState<Array<View>>([
		knowledgeBase && knowledgeBaseEnabled ? { type: "articles" } : { type: "contact" }
	]);
	const [query, setQuery] = useState("");

	const view = history.at(-1)!;
	const canGoBack = history.length > 1 && view.type !== "sent";

	const push = (next: View) => setHistory((previous) => [...previous, next]);
	const back = () => setHistory((previous) => previous.slice(0, -1));
	const home = useCallback(() => setHistory((previous) => previous.slice(0, 1)), []);

	useBackButton(canGoBack, back);

	const articleProps = {
		onArticle: (id: number) => push({ type: "article", id }),
		onContact: () => push({ type: "contact" }),
		onNavigate: (href: string) => {
			onClose();
			void navigate(href);
		}
	};

	return (
		<DrawerOrDialog
			open
			className="desktop:max-w-lg"
			onOpenChange={(open) => {
				if (!open) onClose();
			}}
		>
			<>
				<DialogHeader>
					<div className="flex items-center gap-2">
						{canGoBack && (
							<button
								className="-ml-1 shrink-0 rounded-full p-1 opacity-75 focusable transition-opacity hover:opacity-100"
								type="button"
								onClick={back}
							>
								<ArrowLeft className="size-5" />
								<span className="sr-only">{t("back")}</span>
							</button>
						)}
						<DialogTitle>{title ?? t("contact_us")}</DialogTitle>
					</div>
				</DialogHeader>
				<DialogBody>
					{view.type === "articles" && (
						<SupportArticles {...articleProps} query={query} onQueryChange={setQuery} />
					)}
					{view.type === "article" && (
						<SupportArticleView key={view.id} {...articleProps} id={view.id} onMissing={home} />
					)}
					{view.type === "contact" && (
						<SupportContactForm
							group={group}
							subject={query.trim()}
							onSent={(email) => push({ type: "sent", email })}
						/>
					)}
					{view.type === "sent" && (
						<div className="flex flex-col items-center gap-4 py-4 text-center">
							<MailCheck className="size-12 text-theme-2" />
							<span className="font-montserrat text-lg font-semibold">{t("support_sent_title")}</span>
							<span className="text-black-60 dark:text-white-40">
								{confirmation ?? t("support_sent_description", { email: view.email })}
							</span>
							<Button className="w-full" size="sm" onClick={onClose}>
								{t("close")}
							</Button>
						</div>
					)}
				</DialogBody>
			</>
		</DrawerOrDialog>
	);
};
