import {
	api,

	isWretchError
} from "./common";
import type { Issue } from "./common";

// What the old `/v1/session` routes answer a sign-in with, camelCased by wretch. The session
// itself is refetched from the generated client, so only these fields are read.
interface SignedIn { user: { id: string }; leakedPassword?: boolean }

export interface LoginOptions {
	login: string;
	password: string;
	captcha: string;
	deviceId?: string;
}

export interface VerificationResponse {
	loginId: string;
	email: string;
	leakedPassword?: boolean;
}

export interface VerifyOptions {
	loginId: string;
	code: string;
}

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
	api: api.url("auth"),
	impersonate(userId: string) {
		return this.api.url("/sudo").json({ userId }).post().json<SignedIn>();
	},
	login(options: LoginOptions) {
		return api
			.url("session")
			.json(options)
			.post()
			.unauthorized((reason) => {
				if (isWretchError(reason)) return reason.json;
				throw reason;
			})
			.json<Issue<"account_banned"> | Issue<"invalid_credentials"> | Issue<"login_rate_limit"> | Issue<"verification_email_failed"> | Issue<"verification_rate_limit"> | SignedIn | VerificationResponse>();
	},
	logout() {
		return api.url("session").delete().res();
	},
	revokeImpersonate() {
		return this.api.url("/sudo").delete().json<SignedIn>();
	},
	verify(options: VerifyOptions) {
		return api
			.url("auth/verification")
			.json(options)
			.post()
			.unauthorized((reason) => {
				if (isWretchError(reason)) return reason.json;
				throw reason;
			})
			.json<Issue<"verification_invalid_code"> | Issue<"verification_rate_limit"> | SignedIn>();
	},
	resendVerification(loginId: string) {
		return api
			.url("auth/verification/resend")
			.json({ loginId })
			.post()
			.unauthorized((reason) => {
				if (isWretchError(reason)) return reason.json;
				throw reason;
			})
			.json<Issue<"verification_email_failed"> | Issue<"verification_invalid_code"> | VerificationResponse>();
	},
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
