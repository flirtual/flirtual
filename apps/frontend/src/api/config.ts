import type { WretchOptions } from "wretch";

import type { ConnectionType } from "~/connections";

import { api } from "./common";

export interface Config {
	country: string | null;
	loginProviders: Array<LoginProvider>;
	support: boolean;
	knowledgeBase: boolean;
	dataVersion: string;
}

export type LoginProvider = "email" | ConnectionType;

export const Config = {
	api: api.url("config"),
	get(options: WretchOptions = {}) {
		return this.api
			.options(options)
			.get()
			.json<Config>();
	}
};
