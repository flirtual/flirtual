// The API speaks WebAuthn's JSON forms, with binary fields in base64url
// (https://www.w3.org/TR/webauthn-3/#dictdef-publickeycredentialcreationoptionsjson);
// these turn them into what `navigator.credentials` takes, and its answers back.

type Json = Record<string, any>;

function decode(text: string): ArrayBuffer {
	const base64 = text.replaceAll("-", "+").replaceAll("_", "/");
	return Uint8Array.from(atob(base64), (character) => character.charCodeAt(0)).buffer;
}

function encode(buffer: ArrayBuffer): string {
	return btoa(String.fromCharCode(...new Uint8Array(buffer)))
		.replaceAll("+", "-")
		.replaceAll("/", "_")
		.replace(/=+$/, "");
}

function descriptors(credentials: Array<Json> = []): Array<PublicKeyCredentialDescriptor> {
	return credentials.map((credential) => ({ ...credential, type: "public-key", id: decode(credential.id) }));
}

export function creationOptions(options: Json): PublicKeyCredentialCreationOptions {
	return {
		...options,
		challenge: decode(options.challenge),
		user: { ...options.user, id: decode(options.user.id) },
		excludeCredentials: descriptors(options.excludeCredentials)
	} as PublicKeyCredentialCreationOptions;
}

export function requestOptions(options: Json): PublicKeyCredentialRequestOptions {
	return {
		...options,
		challenge: decode(options.challenge),
		allowCredentials: descriptors(options.allowCredentials)
	};
}

export function registration(credential: PublicKeyCredential) {
	const response = credential.response as AuthenticatorAttestationResponse;

	return {
		attestation_object: encode(response.attestationObject),
		client_data_json: encode(response.clientDataJSON)
	};
}

export function assertion(credential: PublicKeyCredential) {
	const response = credential.response as AuthenticatorAssertionResponse;

	return {
		raw_id: encode(credential.rawId),
		authenticator_data: encode(response.authenticatorData),
		signature: encode(response.signature),
		client_data_json: encode(response.clientDataJSON)
	};
}
