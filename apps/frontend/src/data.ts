import { queryOptions } from "@tanstack/react-query";
import ms from "ms" with { type: "macro" };

import {
	listBanReasons,
	listCountries,
	listDeleteReasons,
	listGames,
	listGenders,
	listInterestCategories,
	listInterests,
	listKinks,
	listLanguages,
	listPlatforms,
	listPrompts,
	listRelationships,
	listReportReasons,
	listSexualities,
	listWarnReasons
} from "@flirtual/api-client";
import type {
	BanReason,
	Country,
	DeleteReason,
	Game,
	Gender,
	Interest,
	InterestCategory,
	Kink,
	Language,
	ListBanReasonsData,
	ListCountriesData,
	ListDeleteReasonsData,
	ListGamesData,
	ListGendersData,
	ListInterestCategoriesData,
	ListInterestsData,
	ListKinksData,
	ListLanguagesData,
	ListPlatformsData,
	ListPromptsData,
	ListRelationshipsData,
	ListReportReasonsData,
	ListSexualitiesData,
	ListWarnReasonsData,
	Platform,
	Prompt,
	Relationship,
	ReportReason,
	Sexuality,
	WarnReason
} from "@flirtual/api-client";
import { development } from "~/const";
import { configOptions } from "~/query";

// Each file of `packages/data` the API serves, by name.
const lists = {
	"ban-reasons": listBanReasons,
	countries: listCountries,
	"delete-reasons": listDeleteReasons,
	games: listGames,
	genders: listGenders,
	"interest-categories": listInterestCategories,
	interests: listInterests,
	kinks: listKinks,
	languages: listLanguages,
	platforms: listPlatforms,
	prompts: listPrompts,
	relationships: listRelationships,
	"report-reasons": listReportReasons,
	sexualities: listSexualities,
	"warn-reasons": listWarnReasons
};

export type DataType = keyof typeof lists;

interface Files {
	"ban-reasons": [BanReason, ListBanReasonsData];
	countries: [Country, ListCountriesData];
	"delete-reasons": [DeleteReason, ListDeleteReasonsData];
	games: [Game, ListGamesData];
	genders: [Gender, ListGendersData];
	"interest-categories": [InterestCategory, ListInterestCategoriesData];
	interests: [Interest, ListInterestsData];
	kinks: [Kink, ListKinksData];
	languages: [Language, ListLanguagesData];
	platforms: [Platform, ListPlatformsData];
	prompts: [Prompt, ListPromptsData];
	relationships: [Relationship, ListRelationshipsData];
	"report-reasons": [ReportReason, ListReportReasonsData];
	sexualities: [Sexuality, ListSexualitiesData];
	"warn-reasons": [WarnReason, ListWarnReasonsData];
}

export type DataEntry<T extends DataType> = Files[T][0];

type Query<T extends DataType> = NonNullable<Files[T][1]["query"]>;

export type DataOrder<T extends DataType = DataType> = NonNullable<Query<T>["order"]>;

function options<T extends DataType>(type: T) {
	return ({ locale, order }: { locale: string; order?: DataOrder<T> }) => queryOptions({
		queryKey: ["data", type, locale, order ?? null] as const,
		queryFn: async ({ client, signal }): Promise<Array<DataEntry<T>>> => {
			const version = await client.ensureQueryData(configOptions())
				.then(({ data_version }) => data_version)
				.catch(() => {});

			const list = lists[type] as unknown as (options: { query: Query<T>; signal: AbortSignal; credentials: RequestCredentials }) => Promise<{ data: Array<DataEntry<T>> }>;
			// Without cookies, so a shared cache can keep the answer.
			const { data } = await list({ query: { locale, order, version } as Query<T>, signal, credentials: development ? "include" : "omit" });
			return data;
		},
		// Popularity changes daily, and games are ordered by it unless asked otherwise.
		staleTime: (order ? order.some((key) => key.endsWith("popularity")) : type === "games")
			? ms("1d")
			: Number.POSITIVE_INFINITY
	});
}

export const banReasonsOptions = options("ban-reasons");
export const countriesOptions = options("countries");
export const deleteReasonsOptions = options("delete-reasons");
export const gamesOptions = options("games");
export const gendersOptions = options("genders");
export const interestCategoriesOptions = options("interest-categories");
export const interestsOptions = options("interests");
export const kinksOptions = options("kinks");
export const languagesOptions = options("languages");
export const platformsOptions = options("platforms");
export const promptsOptions = options("prompts");
export const relationshipsOptions = options("relationships");
export const reportReasonsOptions = options("report-reasons");
export const sexualitiesOptions = options("sexualities");
export const warnReasonsOptions = options("warn-reasons");

export function byId<T extends { id: string }>(entries: Array<T>): Partial<Record<string, T>> {
	return Object.fromEntries(entries.map((entry) => [entry.id, entry]));
}
