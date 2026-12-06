import type {
	Preferences as GeneratedPreferences,
	Session as GeneratedSession,
	User as GeneratedUser,
	Included
} from "@flirtual/api-client";

import type { Profile } from "./profile";

export const userTags = [
	"admin",
	"moderator",
	"beta_tester",
	"debugger",
	"verified",
	"legacy_vrlfp",
	"official",
	"review",
	"dob_locked",
	"reminder_670",
	"reminder_700",
	"reminder_723"
] as const;

export const userTagNames: Record<UserTags, string> = {
	admin: "Admin",
	moderator: "Moderator",
	beta_tester: "Beta Tester",
	debugger: "Debugger",
	verified: "Verified",
	legacy_vrlfp: "Legacy VRLFP",
	official: "Official",
	review: "App Review",
	dob_locked: "DOB Locked",
	reminder_670: "Reminder 670",
	reminder_700: "Reminder 700",
	reminder_723: "Reminder 723"
};

export type UserTags = (typeof userTags)[number];

export const searchTags = [
	"premium_subscription",
	"lifetime_premium",
	"promotional_premium",
	...userTags
] as const;

export const UserStatuses = [
	"registered",
	"finished_profile",
	"onboarded",
	"visible"
] as const;

export type UserStatus = (typeof UserStatuses)[number];

export type UserBan = NonNullable<GeneratedUser["ban"]>;

// Another user, as `getUser` answers with `userInclude`.
export const userInclude = "profile,profile.images,profile.prompts,profile.preferences";
export type User = { profile: Profile } & Included<GeneratedUser, "profile">;

// The signed-in user's settings, as the session includes them.
export type Preferences = Included<
	GeneratedPreferences,
	"email_notifications" | "privacy" | "push_notifications"
>;

// The signed-in user, as `getSession` answers with `sessionInclude`.
export type SessionUser = { preferences: Preferences }
	& Included<User, "connections" | "entitlements" | "passkeys" | "preferences">;

export const sessionInclude = [
	"user",
	...userInclude.split(",").map((path) => `user.${path}`),
	"user.preferences",
	"user.preferences.email_notifications",
	"user.preferences.push_notifications",
	"user.preferences.privacy",
	"user.entitlements",
	"user.connections",
	"user.passkeys"
].join(",");

export type Session = { user: SessionUser } & Included<GeneratedSession, "user">;

export const searchSortKeys = [
	"similarity",
	"created_at",
	"active_at",
	"born_at",
	"email_confirmed_at",
	"auto_shadowbanned_at",
	"indef_shadowbanned_at",
	"warn_shadowbanned_at",
	"payments_banned_at",
	"banned_at",
	"deactivated_at"
] as const;

export function activeEntitlements(user: Pick<SessionUser, "entitlements">) {
	return user.entitlements.filter((entitlement) => entitlement.active);
}
