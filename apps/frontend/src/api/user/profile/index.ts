import type { Profile as GeneratedProfile } from "@flirtual/api-client";

import type { UpdatedAtModel } from "../../common";
import type { ProfileImage } from "./images";

export type ProfilePreferences = {
	agemin?: number;
	agemax?: number;
	genders?: Array<string>;
	kinks?: Array<string>;
} & UpdatedAtModel;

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

export type Profile = {
	displayName?: string;
	biography?: string;
	new?: boolean;
	relationships: Array<ProfileRelationship>;
	domsub?: ProfileDomsub;
	monopoly?: ProfileMonopoly;
	country?: string;
	vrchat?: string | null;
	vrchatName?: string | null;
	discord?: string | null;
	facetime?: string | null;
	playlist?: string | null;
	openness?: number;
	conscientiousness?: number;
	agreeableness?: number;
	languages: Array<string>;
	timezone?: string;
	longitude?: number;
	latitude?: number;
	genders?: Array<string>;
	sexualities?: Array<string>;
	interests?: Array<string>;
	games?: Array<string>;
	platforms?: Array<string>;
	kinks?: Array<string>;
	customInterests: Array<string>;
	preferences?: ProfilePreferences;
	images: Array<ProfileImage>;
	prompts: Array<ProfilePrompt>;
	color1?: string;
	color2?: string;
} & Partial<UpdatedAtModel>;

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

export interface ProfilePrompt {
	prompt: string;
	response: string;
}
