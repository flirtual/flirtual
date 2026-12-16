import type { Image } from "@flirtual/api-client";

// What the uploader reads from a VRChat photo before it is sent.
export interface ProfileImageMetadata {
	authorId: string;
	authorName?: string;
	worldId: string;
	worldName?: string;
}

export type ProfileImage = Image;
