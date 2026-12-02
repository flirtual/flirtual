import { api } from "./common";

export interface SupportArticleSummary {
	id: number;
	title: string;
	snippet: string;
}

export interface SupportArticle {
	id: number;
	title: string;
	body: string;
}

export type SupportGroup = "moderation";

export interface SupportTicket {
	name: string;
	email: string;
	subject: string;
	description: string;
	attachments: Array<File>;
	group?: SupportGroup;
	captcha?: string;
}

export const maxSupportAttachments = 5;
export const maxSupportAttachmentsSize = 15_000_000;

export const Support = {
	api: api.url("support"),
	articles(query: string) {
		return this.api.url("/articles").query(query ? { q: query } : {}).get().json<Array<SupportArticleSummary>>();
	},
	article(id: number) {
		return this.api.url(`/articles/${id}`).get().notFound(() => null).json<SupportArticle | null>();
	},
	createTicket({ attachments, ...ticket }: SupportTicket) {
		const body = new FormData();

		for (const [key, value] of Object.entries(ticket))
			if (value) body.append(key, value);

		for (const attachment of attachments)
			body.append("attachments[]", attachment);

		return this.api.url("/tickets").body(body).post().res();
	}
};
