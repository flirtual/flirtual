import type { DatedModel, UuidModel } from "~/api/common";

export interface ProfileImageMetadata {
	authorId: string;
	authorName?: string;
	worldId: string;
	worldName?: string;
}

export type ProfileImage = {
	originalFile?: string;
	externalId?: string;
	spatialId?: string;
	blurHash?: string;
}
& DatedModel
& Partial<ProfileImageMetadata> & UuidModel;
