import type { FC } from "react";
import type React from "react";
import { useMemo, useState } from "react";
import { useTranslation } from "react-i18next";
import { doNothing } from "remeda";
import { twMerge } from "tailwind-merge";

import IconLightSVG from "@flirtual/assets/icon-light.svg";
import type { User } from "~/api/user";
import { blurHashToDataUrl } from "~/blurhash";
import { urls } from "~/urls";

import { Image } from "./image";
import type { ImageProps } from "./image";

export type UserAvatarProps = {
	user: User | null;
	variant?: string;
} & Omit<ImageProps, "alt" | "src">;

export const UserAvatar: React.FC<UserAvatarProps> = ({
	user,
	variant = "profile",
	...props
}) => {
	const { t } = useTranslation();

	return (
		<UserImage
			{...props}
			alt={t("avatar_alt", {
				name: user
					? user.profile.display_name || t("unnamed_user")
					: t("anonymous")
			})}
			blurHash={user?.profile?.images?.[0]?.blur_hash ?? undefined}
			draggable={false}
			src={urls.userAvatar(user, variant)}
		/>
	);
};

export type UserThumbnailProps = Omit<UserAvatarProps, "height" | "width">;

export const UserThumbnail: FC<UserThumbnailProps> = ({ className, ...props }) => {
	return (
		<UserAvatar
			{...props}
			className={twMerge("rounded-xl", className)}
			height={32}
			variant="icon"
			width={32}
		/>
	);
};

const replayPlaceholder = "bg-brand-gradient";

export type UserImageProps = { src?: string; blurHash?: string } & Omit<ImageProps, "src">;

export const UserImage: React.FC<UserImageProps> = ({ src, blurHash, ...props }) => {
	const [loaded, setLoaded] = useState(false);
	const [failed, setFailed] = useState(false);

	// Memoized so it decodes once per hash (not on every render) and frees with
	// the component. Undefined on the server (no canvas); the resulting mismatch
	// is harmless on this element's style, so it's suppressed below.
	const placeholder = useMemo(
		() => (blurHash ? blurHashToDataUrl(blurHash) : undefined),
		[blurHash]
	);

	if (!src || failed) {
		return (
			<svg
				data-fallback
				suppressHydrationWarning
				className={twMerge(
					"aspect-square shrink-0 bg-cover bg-center bg-no-repeat",
					!placeholder && "bg-brand-gradient",
					props.className
				)}
				style={{
					...(placeholder && { backgroundImage: `url(${placeholder})` }),
					...props.style
				}}
				aria-hidden={props.alt ? undefined : true}
				aria-label={props.alt || undefined}
				height={props.height}
				role={props.alt ? "img" : undefined}
				viewBox="0 0 1 1"
				width={props.width}
			>
				{!placeholder && <image height="0.7" href={IconLightSVG} width="0.7" x="0.15" y="0.15" />}
			</svg>
		);
	}

	const background = loaded ? undefined : placeholder;

	return (
		<Image
			{...props}
			suppressHydrationWarning
			className={`${replayPlaceholder} ${twMerge(
				"aspect-square shrink-0 bg-cover bg-center bg-no-repeat object-cover text-transparent",
				!loaded && "bg-black-30/25",
				props.className
			)}`}
			style={{
				backgroundImage: background ? `url(${background})` : "none",
				...props.style
			}}
			src={src}
			onError={(event) => {
				setFailed(true);
				props.onError?.(event);
			}}
			onLoad={(event) => {
				// The placeholder stays until the photo is decoded: painting it can take a few frames more.
				void event.currentTarget.decode().catch(doNothing).then(() => setLoaded(true));
				props.onLoad?.(event);
			}}
		/>
	);
};
