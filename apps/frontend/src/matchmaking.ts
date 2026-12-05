import type { Errors, GetQueueResponse, ListLikesData, RespondToProspectData } from "@flirtual/api-client";
import { homieMode } from "~/features";

// Never narrow: older matches, likes and conversations still carry "friend".
export const ProspectKind = ["love", "friend"] as const satisfies ReadonlyArray<RespondToProspectData["body"]["kind"]>;
export type ProspectKind = (typeof ProspectKind)[number];

export const prospectKinds = (homieMode
	? ProspectKind
	: ProspectKind.filter((kind) => kind !== "friend")) as ReadonlyArray<ProspectKind>;

export type LikesYouFilters = Pick<NonNullable<ListLikesData["query"]>, "gender" | "kind">;

export const LikesYouGenderFilter = ["man", "woman", "other"] as const satisfies ReadonlyArray<NonNullable<LikesYouFilters["gender"]>>;
export type LikesYouGenderFilter = (typeof LikesYouGenderFilter)[number];

export type ResponseSource = NonNullable<RespondToProspectData["body"]["source"]>;
export type ProspectRespondType = RespondToProspectData["body"]["type"];

export type Queue = GetQueueResponse;

// What someone in trial must do before they see a queue.
export interface QueueIssue { error: "confirm_email" | "finish_profile" }
export type QueueResponse = Queue | QueueIssue;

/** The code the API refused a request with, or null for any other failure. */
export function refusal(reason: unknown): string | null {
	const errors = (reason as Partial<Errors> | null)?.errors;
	return Array.isArray(errors) ? errors[0]?.code ?? null : null;
}
