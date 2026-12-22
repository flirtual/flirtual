import { InAppBrowser } from "@capgo/capacitor-inappbrowser";

import { api } from "~/api/common";
import type { ConnectionType } from "~/connections";
import { getPreferences, setPreferences } from "~/preferences";

export interface AuthorizeOptions {
	type: ConnectionType;
	prompt: string;
	next: string;
	json?: boolean;
	notifications?: boolean;
	signup?: boolean;
	codeChallenge?: string;
}

export interface GrantOptions {
	type: ConnectionType;
	code: string;
	state: string;
	redirect?: string;
	orgScopedId?: string;
	codeVerifier?: string;
}

// The OAuth redirects stay outside the generated client: the browser follows
// them, so they aren't part of the API's REST spec.
const connections = api.url("connections");

export function authorizeUrl(options: AuthorizeOptions) {
	return connections.url("/authorize").query({
		...options,
		...(options.json ? { json: "1" } : {})
	})._url;
}

function authorize(options: Omit<AuthorizeOptions, "json">) {
	return api
		.url(authorizeUrl({ ...options, json: true }), true)
		.get()
		.json<{
		authorizeUrl: string;
		redirectUri: string;
		state?: string;
	}>();
}

function grant(options: GrantOptions) {
	return connections.url("/grant").query(options).get().res();
}

// We don't show user-cancellation errors.
const cancelErrors = ["access_denied", "user_cancelled_authorize"];

let awaitingCallback = false;
const grantedCallbacks = new Set<string>();

interface PendingAuthorization {
	type: ConnectionType;
	state: string;
	verifier: string;
}

const pendingAuthorizationKey = "oauth-pending-authorization";

function base64Url(bytes: Uint8Array) {
	return btoa(String.fromCharCode(...bytes))
		.replaceAll("+", "-")
		.replaceAll("/", "_")
		.replace(/=+$/, "");
}

async function createVerifier() {
	const verifier = base64Url(crypto.getRandomValues(new Uint8Array(32)));
	const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier));
	return { verifier, challenge: base64Url(new Uint8Array(digest)) };
}

async function takePendingAuthorization(type: string, state: string | undefined) {
	const pending = await getPreferences<PendingAuthorization>(pendingAuthorizationKey);
	if (!pending || pending.type !== type || (state && state !== pending.state)) return;

	await setPreferences(pendingAuthorizationKey, null);
	return pending;
}

// Native OAuth connection flow (login/link) via ASWebAuthenticationSession
// (iOS) / Custom Tabs (Android). The provider redirects to an app-scheme deep
// link, which resolves openSecureWindow with the final URL. The redirect URI
// comes from the API (per-environment scheme) and must be registered with the
// provider. Returns the post-grant location, null if the user cancelled, or
// throws provider errors.
export async function authorizeAndGrant(
	type: ConnectionType,
	next: string,
	notifications?: boolean,
	signup?: boolean
): Promise<string | null> {
	const { verifier, challenge } = await createVerifier();
	const { authorizeUrl, redirectUri, state: authorizeState } = await authorize({
		type,
		prompt: "consent",
		next,
		notifications,
		signup,
		codeChallenge: challenge
	});

	const state = authorizeState ?? new URL(authorizeUrl).searchParams.get("state");
	if (state) await setPreferences<PendingAuthorization>(pendingAuthorizationKey, { type, state, verifier });

	let redirectedUri: string;

	awaitingCallback = true;

	try {
		({ redirectedUri } = await InAppBrowser.openSecureWindow({
			authEndpoint: authorizeUrl,
			redirectUri
		}));
	}
	catch (reason) {
		console.error("openSecureWindow error:", reason);
		return null;
	}
	finally {
		awaitingCallback = false;
	}

	grantedCallbacks.add(redirectedUri);
	await setPreferences(pendingAuthorizationKey, null);
	const query = Object.fromEntries(new URL(redirectedUri).searchParams.entries());

	if (query.error) {
		if (cancelErrors.includes(query.error)) return null;
		throw new Error(query.error);
	}
	if (!query.code) return null;

	const response = await grant({
		type,
		code: query.code,
		state: authorizeState ?? query.state,
		orgScopedId: query.org_scoped_id,
		codeVerifier: verifier,
		redirect: "app"
	});

	return response.headers.get("location");
}

export async function grantOrphanedCallback(url: string): Promise<string | null> {
	if (awaitingCallback || grantedCallbacks.has(url)) return null;
	grantedCallbacks.add(url);

	const query = Object.fromEntries(new URL(url).searchParams.entries());
	if (!query.type || !query.code) return null;

	const pending = await takePendingAuthorization(query.type, query.state);
	if (!pending) return null;

	const response = await grant({
		type: pending.type,
		code: query.code,
		state: pending.state,
		orgScopedId: query.org_scoped_id,
		codeVerifier: pending.verifier,
		redirect: "app"
	});

	return response.headers.get("location");
}
