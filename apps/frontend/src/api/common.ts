import ms from "ms" with { type: "macro" };
import wretch from "wretch";
import AbortAddon from "wretch/addons/abort";
import QueryAddon from "wretch/addons/queryString";
import { WretchError } from "wretch/resolver";

import { client, development } from "~/const";
import { refreshModeratorMessage } from "~/hooks/use-moderator-message-refresh";
import { urls } from "~/urls";
import { newIdempotencyKey, toCamelObject, toSnakeObject } from "~/utilities";

import { noteApiRequest } from "./keep-alive";
import { delay, retryWrite, timeout } from "./middleware";

export interface UuidModel {
	id: string;
}

export interface CreatedAtModel {
	createdAt: string;
}

export interface UpdatedAtModel {
	updatedAt: string;
}

export type DatedModel = CreatedAtModel & UpdatedAtModel;

export interface Paginate<T> {
	entries: Array<T>;
	metadata: {
		page: number;
		limit: number;
	};
}

export const emptyPaginate: Paginate<unknown> = {
	entries: [],
	metadata: {
		page: 0,
		limit: 0
	}
};

export type PaginateOptions<T> = {
	limit?: number;
	page?: number;
} & T;

export interface CursorPaginateMetadata {
	next?: string;
	previous?: string;
	page?: number;
}

export interface CursorPaginate<T> {
	data: Array<T>;
	metadata: CursorPaginateMetadata;
}

// Artificially slow requests for debuggers in development, ensuring we can see
// loading/pending states.
let slowRequests = false;

export function setSlowRequests(value: boolean) {
	slowRequests = value;
}

export const api = wretch(urls.api)
	.addon(QueryAddon)
	.addon(AbortAddon())
	.options({
		credentials: "include"
	})
	.middlewares(
		[
			noteApiRequest,
			timeout(ms("30s")),
			retryWrite(ms("15s")),
			development && delay((_, { method }) => slowRequests ? 500 * Math.random() * (method === "GET" ? 1 : 2) : 0)
		].filter(Boolean)
	)
	.customError((error, response) =>
		response
			.clone()
			.json()
			.then(
				(json) => Object.assign(error, { json }),
				() => error
			)
	)
	.catcher(403, (error) => {
		if ((error as WretchIssue).json?.error === "warning_unacknowledged") {
			refreshModeratorMessage();
			throw error;
		}

		if (
			!client
			|| (error as WretchIssue).json?.error !== "account_banned"
			|| location.pathname.endsWith(urls.banned)
		) throw error;

		location.href = urls.banned;
		return new Promise<never>(() => {});
	})
	.defer((wretch, _url, options) => {
		const headers = new Headers(options.headers || {});
		if (headers.get("content-type") === "application/json" && options.transformRequest !== false)
			// @ts-expect-error: Type mismatch, look into this later.
			options.body = JSON.stringify(toSnakeObject(JSON.parse(options.body)));

		const url = new URL(_url);

		return wretch
			.query(
				toSnakeObject(Object.fromEntries(url.searchParams.entries())),
				{ replace: true }
			)
			.headers({
				"idempotency-key": newIdempotencyKey()
			});
	})
	.resolve((resolver) => {
		const _json = resolver.json;
		const json = (async (...arguments_) => {
			const json = await _json.apply(resolver, arguments_);
			return toCamelObject(json);
		}) as typeof resolver.json;

		return Object.assign(resolver, { json });
	});

export interface Issue<T extends string = string, D = Record<string, unknown>> {
	error: T;
	details: D;
}

export type InvalidPropertiesIssue = Issue<
	"invalid_properties",
	Record<string, Array<Issue>>
>;

export type WretchIssue<T extends Issue = Issue> = {
	json: T;
} & Omit<WretchError, "json">;

export function isWretchError(
	error: unknown,
	errorType: "invalid_properties"
): error is WretchIssue<InvalidPropertiesIssue>;
export function isWretchError(error: unknown): error is WretchIssue;
export function isWretchError(
	error: unknown,
	errorType?: string
): error is WretchIssue;
export function isWretchError(
	error: unknown,
	errorType?: string
): error is WretchIssue {
	return (
		error instanceof WretchError
		&& (errorType === undefined
			|| (error as WretchIssue).json?.error === errorType)
	);
}
