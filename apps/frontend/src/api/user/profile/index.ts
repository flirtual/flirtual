import type { Profile as GeneratedProfile, Included } from "@flirtual/api-client";

export const ProfileRelationshipList = [
	"serious",
	"vr",
	"hookups",
	"friends"
] as const satisfies ReadonlyArray<GeneratedProfile["relationship_types"][number]>;
export type ProfileRelationship = (typeof ProfileRelationshipList)[number];

export const ProfileDomsubList = ["dominant", "submissive", "switch"] as const satisfies ReadonlyArray<NonNullable<GeneratedProfile["domsub"]>>;
export type ProfileDomsub = (typeof ProfileDomsubList)[number];

export const ProfileMonopolyList = ["monogamous", "nonmonogamous"] as const satisfies ReadonlyArray<NonNullable<GeneratedProfile["monopoly"]>>;

export type ProfileMonopoly = (typeof ProfileMonopolyList)[number];

// A profile as `userInclude` includes it.
export type Profile = Included<GeneratedProfile, "images" | "preferences" | "prompts">;
export type ProfilePreferences = Profile["preferences"];
export type ProfilePrompt = Profile["prompts"][number];

// eslint-disable-next-line ts/consistent-type-definitions
export type ProfileColors = {
	color1: string;
	color2: string;
};

export const CustomWeightSteps = [
	0,
	0.25,
	0.5,
	0.75,
	1,
	1.5,
	2,
	3.5,
	5
] as const;
