import { ChevronLeft, ChevronRight, Images, ScanSearch, Search, Siren, Trash2 } from "lucide-react";
import { useCallback, useMemo, useState } from "react";
import type React from "react";
import { Trans, useTranslation } from "react-i18next";
import { useSwipeable } from "react-swipeable";
import { twMerge } from "tailwind-merge";

import { deleteImage, quarantineImage } from "@flirtual/api-client";
import type { User } from "~/api/user";
import type { ProfileImage } from "~/api/user/profile/images";
import { Button } from "~/components/button";
import {
	AlertDialog,
	AlertDialogAction,
	AlertDialogCancel,
	AlertDialogContent,
	AlertDialogDescription,
	AlertDialogHeader,
	AlertDialogTitle,
	AlertDialogTrigger
} from "~/components/dialog/alert";
import { DialogFooter } from "~/components/dialog/dialog";
import { vrchat } from "~/features";
import { useBreakpoint } from "~/hooks/use-breakpoint";
import { useDialog } from "~/hooks/use-dialog";
import { useGlobalEventListener } from "~/hooks/use-event-listener";
import { useMountTime } from "~/hooks/use-mount-time";
import { useOptionalSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useLocale } from "~/i18n";
import { intlLocale } from "~/i18n/languages";
import { invalidate, userKey } from "~/query";
import { urls } from "~/urls";

import { Dialog, DialogContent, DialogTitle } from "../dialog/dialog";
import { VRChatIcon } from "../icons";
import { InlineLink } from "../inline-link";
import { Tooltip, TooltipContent, TooltipTrigger } from "../tooltip";
import { UserImage } from "../user-avatar";
import { SearchImageDialog } from "./dialogs/search-image";
import { SearchWorldDialog } from "./dialogs/search-world";

export interface ProfileImageDisplayProps {
	user: User;
	children: React.ReactNode;
	current: boolean;
}

interface SingleImageProps {
	image: ProfileImage;
	own: boolean;
	className?: string;
	priority?: boolean;
	large?: boolean;
}

const reverseSearchEngines = [
	{
		name: "Google Lens",
		url: (url: string) =>
			`https://lens.google.com/uploadbyurl?url=${encodeURIComponent(url)}`
	},
	{
		name: "Yandex",
		url: (url: string) =>
			`https://yandex.com/images/search?url=${encodeURIComponent(
				url
			)}&rpt=imageview`
	},
	{
		name: "Bing",
		url: (url: string) =>
			`https://www.bing.com/images/search?q=imgurl:${encodeURIComponent(
				url
			)}&view=detailv2&iss=sbi&FORM=IRSBIQ`
	}
];

function reverseSearch(url: string) {
	const variants = [
		url,
		urls.arbitraryImage(url, { flip: "h" }),
		urls.arbitraryImage(url, { gravity: "face", fit: "cover", width: 768, height: 768 })
	];

	for (const engine of reverseSearchEngines) {
		for (const variant of variants) {
			window.open(engine.url(variant), "_blank");
		}
	}
}

const SingleImage: React.FC<SingleImageProps> = (props) => {
	const { className, image, own, large = false, priority = false } = props;
	const narrow = useBreakpoint("narrow");
	const full = large || narrow;

	return (
		<UserImage
			alt=""
			blurHash={image.blur_hash ?? undefined}
			className={twMerge(className, large && "bg-black-90 object-contain")}
			data-sensitive={!own || undefined}
			height={full ? undefined : 512}
			priority={priority}
			src={urls.image(image, full ? "full" : "profile")}
			width={full ? undefined : 512}
		/>
	);
};

export const ImageToolbar: React.FC<{
	userId?: string;
	onDeleted?: () => Promise<unknown>;
} & (
	| { image: ProfileImage; url?: undefined }
	| { image?: undefined; url: string }
)> = ({ image, url, userId, onDeleted }) => {
	const { t } = useTranslation();
	const [locale] = useLocale();
	const now = useMountTime();
	const dialogs = useDialog();

	const toasts = useToast();

	const deleted = async () => {
		if (userId) await invalidate({ queryKey: userKey(userId) });
		await onDeleted?.();
	};

	const searchUrl = image ? urls.image(image, "full") : url;

	const formattedUploadTime = image?.created_at && new Intl.RelativeTimeFormat(intlLocale(locale)).format(
		Math.round((new Date(image.created_at).getTime() - now) / (1000 * 60 * 60 * 24)),
		"day"
	);

	return (
		<div className="flex w-full shrink-0 items-center justify-between gap-4 bg-brand-gradient p-4 pr-[calc(1rem+var(--safe-area-inset-right,0rem))] pl-[calc(1rem+var(--safe-area-inset-left,0rem))] text-white-20 desktop:px-4">
			<div className="min-w-0 break-words select-children">
				{formattedUploadTime && (
					<Trans
						values={{
							uploaded: formattedUploadTime
						}}
						i18nKey="uploaded_date"
					/>
				)}
				{vrchat && image?.author_id && image.world_id && (
					<>
						{" "}
						<Trans
							components={{
								name: (
									<InlineLink data-sensitive className="text-white-10 underline" href={urls.vrchatProfile(image.author_id)}>
										{image.author_name || image.author_id}
									</InlineLink>
								),
								world: (
									<InlineLink data-sensitive className="text-white-10 underline" href={urls.vrchatWorld(image.world_id)}>
										{image.world_name || "_"}
									</InlineLink>
								)
							}}
							i18nKey="photo_taken_by"
						/>
					</>
				)}
			</div>
			<div className="flex shrink-0 gap-8 text-white-20">
				<div className="flex gap-4">
					<Tooltip>
						<TooltipTrigger asChild>
							<button
								type="button"
								onClick={() => {
									const dialog = (
										<SearchImageDialog
											source={image ? { imageId: image.id } : { url }}
											onClose={() => dialogs.remove(dialog)}
										/>
									);
									dialogs.add(dialog);
								}}
							>
								<Images className="size-5" strokeWidth={2} />
							</button>
						</TooltipTrigger>
						<TooltipContent>{t("search_image_internal")}</TooltipContent>
					</Tooltip>
					{searchUrl && (
						<Tooltip>
							<TooltipTrigger asChild>
								<button
									type="button"
									onClick={() => reverseSearch(searchUrl)}
								>
									<Search className="size-5" strokeWidth={2} />
								</button>
							</TooltipTrigger>
							<TooltipContent>{t("search_image_external")}</TooltipContent>
						</Tooltip>
					)}
				</div>
				{image && (
					<div className="flex gap-4">
						<AlertDialog>
							<Tooltip>
								<TooltipTrigger asChild>
									<AlertDialogTrigger asChild>
										<button type="button">
											<Siren className="size-5" />
										</button>
									</AlertDialogTrigger>
								</TooltipTrigger>
								<TooltipContent>Delete illegal image</TooltipContent>
							</Tooltip>
							<AlertDialogContent>
								<AlertDialogHeader>
									<AlertDialogTitle>Delete illegal image?</AlertDialogTitle>
								</AlertDialogHeader>
								<AlertDialogDescription>
									The image will be quarantined to meet legal reporting requirements.
								</AlertDialogDescription>
								<DialogFooter>
									<AlertDialogCancel asChild>
										<Button kind="tertiary" size="sm">
											{t("cancel")}
										</Button>
									</AlertDialogCancel>
									<AlertDialogAction asChild>
										<Button
											size="sm"
											onClick={async () => {
												await quarantineImage({ path: { image_id: image.id } })
													.then(() => toasts.add(t("image_deleted")))
													.catch(toasts.addError);

												await deleted();
											}}
										>
											{t("delete_image")}
										</Button>
									</AlertDialogAction>
								</DialogFooter>
							</AlertDialogContent>
						</AlertDialog>
						{image.profile_id && (
							<Tooltip>
								<TooltipTrigger asChild>
									<button
										type="button"
										onClick={async () => {
											await deleteImage({ path: { profile_id: image.profile_id!, image_id: image.id } })
												.then(() => toasts.add(t("image_deleted")))
												.catch(toasts.addError);

											await deleted();
										}}
									>
										<Trash2 className="size-5" />
									</button>
								</TooltipTrigger>
								<TooltipContent>{t("delete_image")}</TooltipContent>
							</Tooltip>
						)}
					</div>
				)}
			</div>
		</div>
	);
};

export const ProfileImageDisplay: React.FC<ProfileImageDisplayProps> = ({
	user,
	children,
	current
}) => {
	const images = useMemo(() => user.profile.images.slice(0, 15), [user.profile.images]);
	const firstImageId = images[0]?.id;
	const [expandedImage, setExpandedImage] = useState(false);
	const session = useOptionalSession();
	const own = session?.user.id === user.id;
	const dialogs = useDialog();
	const { t } = useTranslation();

	const [imageId, setImageId] = useState(firstImageId);

	const canSearchWorld
		= !!session?.user?.tags?.includes("moderator")
			|| (!!session && session.user.id === user.id && !!session.user.premium);

	const [shownImages, setShownImages] = useState(images);
	if (shownImages !== images) {
		setShownImages(images);

		const remaining = new Set(images.map(({ id }) => id));
		if (!imageId || !remaining.has(imageId)) {
			const index = shownImages.findIndex(({ id }) => id === imageId);
			const neighbour = index === -1
				? undefined
				: (shownImages.slice(index + 1).find(({ id }) => remaining.has(id))
					?? shownImages.slice(0, index).findLast(({ id }) => remaining.has(id)));

			setImageId(neighbour?.id ?? firstImageId);
			if (!neighbour) setExpandedImage(false);
		}
	}

	const currentImage = useMemo(
		() => images.find((image) => image.id === imageId) ?? null,
		[imageId, images]
	);

	const set = useCallback(
		(direction: -1 | 0 | 1, imageId?: string) => {
			setImageId((currentImageId) => {
				if (imageId !== undefined) return imageId;

				const currentImageIndex
					= images.findIndex((image) => image.id === currentImageId) ?? 0;

				const newImageOffset = currentImageIndex + direction;
				const newImageId
					= images[
						(newImageOffset < 0 ? images.length - 1 : newImageOffset)
						% images.length
					]?.id;
				return newImageId;
			});
		},
		[images]
	);

	const swipeHandlers = useSwipeable({
		onSwipedLeft: () => set(1),
		onSwipedRight: () => set(-1),
		preventScrollOnSwipe: true
	});

	useGlobalEventListener(
		"document",
		"keydown",
		useCallback(
			(event) => {
				if (
					event.defaultPrevented
					|| document.querySelectorAll("[role=\"dialog\"][data-state=\"open\"], [role=\"alertdialog\"][data-state=\"open\"], [role=\"menu\"][data-state=\"open\"], [role=\"listbox\"][data-state=\"open\"]").length > (expandedImage ? 1 : 0)
					|| event.ctrlKey
					|| event.metaKey
				)
					return;

				if (event.key === "ArrowLeft") set(-1);
				if (event.key === "ArrowRight") set(1);
				if (event.key === "f") setExpandedImage(true);
				if (event.key === "Escape") setExpandedImage(false);
			},
			[set, expandedImage]
		),
		current
	);

	return (
		<div className="@container relative shrink-0 overflow-hidden" {...swipeHandlers}>
			<div data-dark-backdrop className="relative flex aspect-square shrink-0 bg-black-70 split:aspect-square! narrow:aspect-video">
				{currentImage
					? (
							images.map((image, imageIndex) => (
								<SingleImage
									key={image.id}
									className={twMerge(
										"size-full transition-opacity duration-300",
										image.id === imageId ? "opacity-100" : "absolute opacity-0"
									)}
									image={image}
									own={own}
									priority={imageIndex === 0}
								/>
							))
						)
					: <UserImage alt="" className="size-full" />}
				{currentImage && (
					<div className="pointer-events-none absolute flex size-full items-center justify-center">
						<button
							className="pointer-events-auto size-full"
							type="button"
							onClick={() => setExpandedImage(true)}
						/>
						<Dialog open={expandedImage} onOpenChange={setExpandedImage}>
							<DialogContent
								border={false}
								className="flex max-w-full flex-col overflow-hidden rounded-none outline-hidden desktop:max-w-[95svw] desktop:rounded-xl"
								onOpenAutoFocus={(event) => {
									event.preventDefault();
									(event.currentTarget as HTMLElement | null)?.focus();
								}}
							>
								<DialogTitle className="sr-only">{t("view_image")}</DialogTitle>
								<div className="relative flex max-h-[80vh] min-h-0 w-full flex-col items-center bg-black-90">
									{images.length > 1 && (
										<div className="absolute z-10 flex size-full">
											<button
												className="group flex h-full w-1/4 items-center justify-start px-8 pl-[calc(2rem+var(--safe-area-inset-left,0rem))] opacity-70 outline-hidden transition-opacity hover:opacity-100 desktop:px-8"
												type="button"
												onClick={() => set(-1)}
											>
												<ChevronLeft className="size-10 shrink-0 rounded-md text-white-10 drop-shadow-sm group-focus-visible:ring-2 group-focus-visible:ring-white-10" />
											</button>
											<button
												className="group ml-auto flex h-full w-1/4 items-center justify-end px-8 pr-[calc(2rem+var(--safe-area-inset-right,0rem))] opacity-70 outline-hidden transition-opacity hover:opacity-100 desktop:px-8"
												type="button"
												onClick={() => set(1)}
											>
												<ChevronRight className="size-10 shrink-0 rounded-md text-white-10 drop-shadow-sm group-focus-visible:ring-2 group-focus-visible:ring-white-10" />
											</button>
										</div>
									)}
									<SingleImage
										large
										priority
										className="relative! aspect-auto size-auto! max-h-[80vh] min-h-0 shrink object-cover touch-callout-default"
										image={currentImage}
										own={own}
									/>
									{vrchat && currentImage.world_id && (
										<div className="absolute right-[calc(0.5rem+var(--safe-area-inset-right,0rem))] bottom-2 z-20 flex items-center gap-2 rounded-full bg-black-70/80 px-2 pt-1 pb-[3px] text-xs text-white-20 opacity-80 shadow-brand-1 transition-opacity hover:opacity-100 desktop:right-4 desktop:bottom-4 desktop:gap-4 desktop:pt-2 desktop:pr-3.5 desktop:pb-1.5 desktop:pl-3 desktop:text-sm">
											<InlineLink
												className="flex items-center gap-1.5 desktop:gap-2"
												highlight={false}
												href={urls.vrchatWorld(currentImage.world_id)}
											>
												<VRChatIcon className="size-3.5 desktop:size-4" />
												<span data-sensitive className="max-w-56 truncate desktop:max-w-80 desktop:pb-0">{currentImage.world_name || "_"}</span>
											</InlineLink>
											{canSearchWorld && (
												<button
													className="-mr-0.5 ml-1 inline-flex shrink-0 items-center self-center transition-opacity hover:opacity-80"
													type="button"
													onClick={() => {
														const dialog = (
															<SearchWorldDialog
																worldId={currentImage.world_id!}
																worldName={currentImage.world_name ?? null}
																onClose={() => dialogs.remove(dialog)}
															/>
														);
														dialogs.add(dialog);
													}}
												>
													<ScanSearch className="-mt-px block size-4 desktop:-mt-0.5 desktop:size-5" />
												</button>
											)}
										</div>
									)}
								</div>
								{session?.user?.tags?.includes("moderator") && (
									<ImageToolbar image={currentImage} userId={user.id} />
								)}
							</DialogContent>
						</Dialog>
					</div>
				)}
				{images.length > 1 && (
					<>
						<div className="pointer-events-none absolute flex size-full">
							<button
								className="group pointer-events-auto flex h-full w-[calc(25%+min(var(--content-inset-left,0rem),max(0rem,(50cqw+1.25rem-var(--side-bar-top,0rem))*1000)))] items-center justify-start px-6 pl-[calc(1.5rem+min(var(--content-inset-left,0rem),max(0rem,(50cqw+1.25rem-var(--side-bar-top,0rem))*1000)))] opacity-70 outline-hidden transition-opacity hover:opacity-100"
								type="button"
								onClick={() => set(-1)}
							>
								<ChevronLeft className="size-10 shrink-0 rounded-md text-white-10 drop-shadow-sm group-focus-visible:ring-2 group-focus-visible:ring-white-10" />
							</button>
							<button
								className="group pointer-events-auto ml-auto flex h-full w-[calc(25%+min(var(--content-inset-right,0rem),max(0rem,(50cqw+1.25rem-var(--side-bar-top,0rem))*1000)))] items-center justify-end px-6 pr-[calc(1.5rem+min(var(--content-inset-right,0rem),max(0rem,(50cqw+1.25rem-var(--side-bar-top,0rem))*1000)))] opacity-70 outline-hidden transition-opacity hover:opacity-100"
								type="button"
								onClick={() => set(1)}
							>
								<ChevronRight className="size-10 shrink-0 rounded-md text-white-10 drop-shadow-sm group-focus-visible:ring-2 group-focus-visible:ring-white-10" />
							</button>
						</div>

						<div className="pointer-events-auto absolute top-0 flex w-full px-8 pr-[calc(2rem+var(--top-clearance-right,0rem))] pl-[calc(2rem+var(--top-clearance-left,0rem))]">
							<div className="-mx-1 flex grow items-center">
								{images.map((image) => (
									<button
										key={image.id}
										className="group grow px-1 py-6 pt-[max(calc(var(--status-bar-inset-top,var(--safe-area-inset-top,0rem))+0.25rem),1.5rem)] desktop:pt-6"
										type="button"
										onClick={() => set(0, image.id)}
									>
										<div
											className={twMerge(
												"h-2 rounded-full transition-all duration-150 group-hover:bg-white-10/50 group-hover:shadow-brand-1",
												image.id === imageId
													? "bg-white-10/50 shadow-brand-1"
													: "bg-black-70/50"
											)}
										/>
									</button>
								))}
							</div>
						</div>
					</>
				)}
				<div className="pointer-events-none absolute bottom-0 h-1/3 w-full bg-linear-to-b from-transparent via-black-90/20 to-black-90/60">
					{children}
				</div>
			</div>
		</div>
	);
};
