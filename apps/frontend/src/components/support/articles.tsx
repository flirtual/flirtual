import { ChevronRight, LoaderCircle, Search } from "lucide-react";
import ms from "ms" with { type: "macro" };
import type { FC } from "react";
import { Suspense, useDeferredValue, useEffect } from "react";
import { useTranslation } from "react-i18next";

import { apiErrorCode, getSupportArticle, searchSupportArticles } from "@flirtual/api-client";
import { InputText } from "~/components/inputs";
import { articleHtml } from "~/html";
import { useQuery } from "~/query";

import { Button } from "../button";
import { resolveArticleLink } from "./links";

export const SupportLoading: FC = () => (
	<div className="flex justify-center py-8 opacity-75">
		<LoaderCircle className="size-6 animate-spin" />
	</div>
);

export const ContactPrompt: FC<{ onContact: () => void }> = ({ onContact }) => {
	const { t } = useTranslation();

	return (
		<div className="flex flex-col items-center gap-3 border-t border-black-90/10 pt-4 text-center dark:border-white-10/10">
			<span className="text-black-60 dark:text-white-40">{t("support_still_need_help")}</span>
			<Button className="w-full" size="sm" onClick={onContact}>
				{t("contact_us")}
			</Button>
		</div>
	);
};

const ArticleList: FC<{ query: string; onArticle: (id: number) => void }> = ({ query, onArticle }) => {
	const { t } = useTranslation();

	const articles = useQuery({
		queryKey: ["support", "articles", query],
		queryFn: async ({ signal }) => (await searchSupportArticles({ query: query ? { query } : undefined, signal })).data,
		staleTime: ms("15m")
	});

	if (articles.length === 0)
		return <p className="py-4 text-center text-black-60 dark:text-white-40">{t("no_results")}</p>;

	return (
		<div className="flex flex-col gap-2">
			{!query && (
				<span className="font-montserrat font-semibold">{t("support_suggested_articles")}</span>
			)}
			<ul className="flex flex-col gap-2">
				{articles.map((article) => (
					<li key={article.id}>
						<button
							className="flex w-full items-center gap-2 rounded-xl bg-white-40 px-4 py-3 text-left shadow-brand-1 focusable hover:brightness-95 dark:bg-black-60 dark:hover:brightness-110"
							type="button"
							onClick={() => onArticle(article.id)}
						>
							<span className="flex min-w-0 flex-1 flex-col">
								<span className="font-semibold">{article.title}</span>
								{query && article.snippet && (
									<span className="line-clamp-2 text-sm text-black-60 dark:text-white-40">{article.snippet}</span>
								)}
							</span>
							<ChevronRight className="size-5 shrink-0 opacity-50" />
						</button>
					</li>
				))}
			</ul>
		</div>
	);
};

export interface SupportArticlesProps {
	query: string;
	onQueryChange: (query: string) => void;
	onArticle: (id: number) => void;
	onContact: () => void;
}

export const SupportArticles: FC<SupportArticlesProps> = ({ query, onQueryChange, onArticle, onContact }) => {
	const { t } = useTranslation();
	const deferredQuery = useDeferredValue(query.trim());

	return (
		<div className="flex flex-col gap-4">
			<InputText
				aria-label={t("search")}
				enterKeyHint="search"
				Icon={Search}
				placeholder={t("search")}
				value={query}
				onChange={onQueryChange}
			/>
			<Suspense fallback={<SupportLoading />}>
				<ArticleList query={deferredQuery} onArticle={onArticle} />
			</Suspense>
			{deferredQuery && <ContactPrompt onContact={onContact} />}
		</div>
	);
};

export interface SupportArticleViewProps {
	id: number;
	onArticle: (id: number) => void;
	onContact: () => void;
	onNavigate: (href: string) => void;
	onMissing: () => void;
}

const ArticleBody: FC<SupportArticleViewProps> = ({ id, onArticle, onContact, onNavigate, onMissing }) => {
	const article = useQuery({
		queryKey: ["support", "article", id],
		queryFn: async ({ signal }) => {
			try {
				return (await getSupportArticle({ path: { article_id: id }, signal })).data;
			}
			catch (reason) {
				if (apiErrorCode(reason) === "not_found") return null;
				throw reason;
			}
		},
		staleTime: ms("15m")
	});

	useEffect(() => {
		if (!article) onMissing();
	}, [article, onMissing]);

	if (!article) return null;

	return (
		<article className="flex flex-col gap-2 select-children">
			<h2 className="font-montserrat text-xl font-semibold">{article.title}</h2>
			<div
				className="prose max-w-none dark:prose-invert prose-p:my-3 prose-a:text-theme-2 prose-li:my-1"
				// eslint-disable-next-line react-dom/no-dangerously-set-innerhtml
				dangerouslySetInnerHTML={{ __html: articleHtml(article.body) }}
				onClick={(event) => {
					const href = (event.target as Element).closest("a")?.getAttribute("href");
					if (!href) return;

					const link = resolveArticleLink(href);
					if (link.type === "external") return;

					event.preventDefault();
					if (link.type === "article") onArticle(link.id);
					else if (link.type === "contact") onContact();
					else onNavigate(link.href);
				}}
			/>
		</article>
	);
};

export const SupportArticleView: FC<SupportArticleViewProps> = (props) => (
	<div className="flex flex-col gap-4">
		<Suspense fallback={<SupportLoading />}>
			<ArticleBody {...props} />
		</Suspense>
		<ContactPrompt onContact={props.onContact} />
	</div>
);
