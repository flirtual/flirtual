import type { Profile as GeneratedProfile, Included } from "@flirtual/api-client";
import { vrTags } from "~/features";

import type { ProfileImage } from "./images";

export const ProfileRelationshipList = [
	"serious",
	"vr",
	"hookups",
	"friends"
] as const satisfies ReadonlyArray<GeneratedProfile["relationship_types"][number]>;
export type ProfileRelationship = (typeof ProfileRelationshipList)[number];

export const ProfileRelationshipLabels = vrTags
	? {
			serious: "serious_dating_hint",
			vr: "casual_dating_hint",
			hookups: "hookups_hint",
			friends: "new_friends"
		} as const
	: {
			serious: "serious_dating",
			vr: "casual_dating",
			hookups: "hookups",
			friends: "new_friends"
		} as const;

export const ProfileDomsubList = ["dominant", "submissive", "switch"] as const satisfies ReadonlyArray<NonNullable<GeneratedProfile["domsub"]>>;
export type ProfileDomsub = (typeof ProfileDomsubList)[number];

export const ProfileMonopolyList = ["monogamous", "nonmonogamous"] as const satisfies ReadonlyArray<NonNullable<GeneratedProfile["monopoly"]>>;

export type ProfileMonopoly = (typeof ProfileMonopolyList)[number];

// A profile as `userInclude` includes it.
export type Profile = { images: Array<ProfileImage> } & Included<GeneratedProfile, "images" | "preferences" | "prompts">;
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
