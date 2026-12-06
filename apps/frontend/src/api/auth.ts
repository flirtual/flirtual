import {
	api,

	isWretchError
} from "./common";
import type { Issue } from "./common";

// What `/v1/connections/grant` answers a sign-in with, camelCased by wretch. The session itself
// is refetched from the generated client, so only these fields are read.
interface SignedIn { user: { id: string } }

export interface SocialLoginOptions {
	provider: "apple" | "google" | "meta";
	idToken: string;
	authorizationCode?: string;
	deviceId?: string;
	notifications?: boolean;
	signup?: boolean;
}

export interface SocialLoginLinkResponse {
	status: "already_linked" | "linked";
}

export const Authentication = {
	socialLogin(options: SocialLoginOptions) {
		return api
			.url("connections/grant")
			.json({ type: options.provider, ...options })
			.post()
			.unauthorized((reason) => {
				if (isWretchError(reason)) return reason.json;
				throw reason;
			})
			.json<Issue<"account_banned"> | Issue<"invalid_token"> | Issue<"token_expired"> | SignedIn | SocialLoginLinkResponse>();
	}
};
