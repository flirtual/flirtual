import ms from "ms" with { type: "macro" };

import type { GetConfigResponse } from "@flirtual/api-client";
import { configOptions, useQuery } from "~/query";

export type Config = GetConfigResponse;

const refreshed = {
	staleTime: ms("15m"),
	refetchInterval: ms("15m"),
	refetchOnWindowFocus: "always"
} as const;

export function useConfig(): Config {
	return useQuery({ ...configOptions(), ...refreshed });
}

export function useOptionalConfig(): Config | null {
	return useQuery({ ...configOptions(), ...refreshed, placeholderData: null });
}

export function ConfigSubscriber() {
	useConfig();
	return null;
}
