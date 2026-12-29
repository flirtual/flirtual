import ms from "ms" with { type: "macro" };

import type { GetConfigResponse } from "@flirtual/api-client";
import { configOptions, useQuery } from "~/query";

import { useHydrated } from "./use-hydrated";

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
	const config = useQuery({ ...configOptions(), ...refreshed, placeholderData: null });
	// Often here before the page hydrates, and a prerendered page was rendered without it.
	return useHydrated() ? config : null;
}

export function ConfigSubscriber() {
	useConfig();
	return null;
}
