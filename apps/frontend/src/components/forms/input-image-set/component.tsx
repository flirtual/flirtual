import type * as UppyReact from "@uppy/react";
import { ImagePlus } from "lucide-react";
import {
	useCallback,
	useEffect,
	useRef,
	useState
} from "react";
import type { ComponentProps, Dispatch, FC } from "react";
import { useTranslation } from "react-i18next";
import { groupBy } from "remeda";
import { twMerge } from "tailwind-merge";

import type { ProfileImageMetadata } from "~/api/user/profile/images";
import { useDevice } from "~/hooks/use-device";
import { useOptionalSession } from "~/hooks/use-session";
import { useTheme } from "~/hooks/use-theme";
import { useToast } from "~/hooks/use-toast";
import { lazy, loadWithRetry } from "~/lazy";
import { urls } from "~/urls";

import { ArrangeableImage } from "../../arrangeable-image";
import { Button } from "../../button";
import {
	Dialog,
	DialogBody,
	DialogContent,
	DialogHeader,
	DialogTitle
} from "../../dialog/dialog";
import { UserImage } from "../../user-avatar";
import { SortableGrid, SortableItem } from "../sortable";
import { allowedFileTypes } from "./file-types";
import type { createUploader, UppyfileData, UppyfileMeta } from "./uploader";

type Uploader = ReturnType<typeof createUploader>;

// Uppy is several times larger than the rest of this, and only adding photos needs it.
const Dashboard = lazy<ComponentProps<typeof UppyReact.Dashboard<UppyfileMeta, UppyfileData>>>(() => import("./uploader").then(({ Dashboard }) => Dashboard));
const DragDrop = lazy<ComponentProps<typeof UppyReact.DragDrop<UppyfileMeta, UppyfileData>>>(() => import("./uploader").then(({ DragDrop }) => DragDrop));
const StatusBar = lazy<ComponentProps<typeof UppyReact.StatusBar<UppyfileMeta, UppyfileData>>>(() => import("./uploader").then(({ StatusBar }) => StatusBar));

export type ImageSetValue = {
	// An image's id, or for a new upload (`uploaded`), its object key.
	id: string;
	uploaded?: true;
	src?: string;
	fullSrc?: string;
	blurHash?: string;
	stereo?: boolean;
}
& Partial<ProfileImageMetadata>;

export interface InputImageSetProps {
	value: Array<ImageSetValue>;
	onChange: Dispatch<Array<ImageSetValue>>;
	id?: string;
	type?: "profile" | "report";
	max?: number;
}

export const InputImageSet: FC<InputImageSetProps> = (props) => {
	const { value, onChange, type = "profile", max } = props;

	const authenticated = !!useOptionalSession();
	const [theme] = useTheme();
	const { native, apple } = useDevice();
	const [uppy, setUppy] = useState<Uploader | null>(null);
	const [uppyVisible, setUppyVisible] = useState(false);
	const [dragging, setDragging] = useState(false);
	const [fullPreviewId, setFullPreviewId] = useState<string | null>(null);
	const toast = useToast();
	const { t } = useTranslation();

	const fullPreviewImage = value.find(({ id }) => id === fullPreviewId);

	// Uploads outlive the render that started them, so append to the latest value.
	const valueReference = useRef(value);
	const onChangeReference = useRef(onChange);
	const toastReference = useRef(toast);
	const fileInputReference = useRef<HTMLInputElement>(null);

	useEffect(() => {
		valueReference.current = value;
	}, [value]);

	useEffect(() => {
		onChangeReference.current = onChange;
		toastReference.current = toast;
	});

	const handleUploadSuccess = useCallback((meta: UppyfileMeta) => {
		const next = [
			...valueReference.current,
			{
				id: meta.id,
				uploaded: true as const,
				src: urls.media(meta.id, "uploads"),
				fullSrc: urls.media(meta.id, "uploads"),
				stereo: meta.stereo,
				authorId: meta.authorId,
				authorName: meta.authorName,
				worldId: meta.worldId,
				worldName: meta.worldName
			}
		];

		valueReference.current = next;
		onChangeReference.current(next);
	}, []);

	useEffect(() => {
		if (!authenticated) return;

		let cancelled = false;
		let instance: Uploader | undefined;

		void loadWithRetry(() => import("./uploader"))
			.then(({ createUploader }) => {
				if (cancelled) return;

				instance = createUploader({
					type,
					native,
					apple,
					t,
					onUpload: handleUploadSuccess,
					onError: (message) => toastReference.current.add({ type: "error", value: message }),
					onVisible: setUppyVisible,
					onDragging: setDragging
				});
				setUppy(instance);
			})
			.catch((reason) => {
				if (!cancelled) toastReference.current.addError(reason);
			});

		return () => {
			cancelled = true;
			instance?.destroy();
		};
	}, [authenticated, handleUploadSuccess, type, native, apple, t]);

	const sortableItems = value.map(({ id }, index) => id || index);

	return (
		<>
			{type === "profile" && uppy && (
				<Dialog
					open={uppyVisible}
					onOpenChange={(visible) => setUppyVisible(visible)}
				>
					<DialogContent>
						<DialogHeader>
							<DialogTitle>{t("upload_pictures")}</DialogTitle>
						</DialogHeader>
						<DialogBody>
							<Dashboard
								showProgressDetails
								proudlyDisplayPoweredByUppy={false}
								theme={theme}
								uppy={uppy}
							/>
						</DialogBody>
					</DialogContent>
				</Dialog>
			)}
			<SortableGrid
				disabled={!!fullPreviewId}
				values={sortableItems}
				onChange={(newSortableItems) => {
					const keyedValue = groupBy(value, ({ id }) => id);
					onChange(
						newSortableItems.map((id) => keyedValue[id]?.[0]).filter(Boolean)
					);
				}}
			>
				<div className="grid grid-cols-3 gap-2">
					{value.map((image, imageIndex) =>
						type === "profile"
						|| !image.id?.includes(".")
						|| /\.(?:jpg|jpeg|png|gif|webm)$/i.test(image.id)
							? (
									<SortableItem id={image.id} key={image.id}>
										<ArrangeableImage
											className={max && (imageIndex + 1 > max) ? "opacity-25" : ""}
											data-sensitive={type === "report" || undefined}
											src={image.src}
											onDelete={() => {
												onChange?.(value.filter((_, index) => imageIndex !== index));
											}}
											onFullscreen={() => setFullPreviewId(image.id)}
										/>
									</SortableItem>
								)
							: (
									<div key={image.id} className="m-auto">
										{image.id.split("-").pop()}
									</div>
								)
					)}
					{fullPreviewImage && (
						<ArrangeableImageDialog
							data-sensitive={type === "report" || undefined}
							image={fullPreviewImage}
							onOpenChange={(visible) => {
								if (!visible) setFullPreviewId(null);
							}}
						/>
					)}
					{type === "profile"
						? (
								<>
									<Button
										className={twMerge(
											"flex aspect-square size-full cursor-pointer items-center justify-center rounded-xl bg-brand-gradient focusable",
											(dragging || !uppy) && "animate-pulse"
										)}
										disabled={!uppy}
										tabIndex={0}
										onClick={() => {
											if (uppy?.getFiles().length) return setUppyVisible(true);
											fileInputReference.current?.click();
										}}
									>
										<ImagePlus className="size-10 text-white-20" />
									</Button>
									<input
										multiple
										accept={allowedFileTypes.join(",")}
										className="hidden"
										ref={fileInputReference}
										type="file"
										onChange={(event) => {
											const { files } = event.currentTarget;
											if (!uppy || !files?.length) return;

											uppy.addFiles([...files].map((file) => ({
												source: "file-input",
												name: file.name,
												type: file.type,
												data: file
											})));

											event.currentTarget.value = "";
											setUppyVisible(true);
										}}
									/>
								</>
							)
						: (
								uppy && (
									<DragDrop
									// @ts-expect-error: no
										className={twMerge(
											"flex aspect-square size-full cursor-pointer items-center justify-center rounded-xl bg-brand-gradient shadow-brand-1 focusable",
											dragging && "animate-pulse"
										)}
										uppy={uppy}
									/>
								)
							)}
				</div>
				{type === "report" && uppy && <StatusBar uppy={uppy} />}
			</SortableGrid>
		</>
	);
};

const ArrangeableImageDialog: React.FC<{
	"data-sensitive"?: boolean;
	image: ImageSetValue;
	onOpenChange: Dispatch<boolean>;
}> = ({ image, onOpenChange, ...props }) => {
	const { t } = useTranslation();

	return (
		<Dialog open onOpenChange={onOpenChange}>
			<DialogContent className="pointer-events-none w-fit overflow-hidden p-0 desktop:max-w-[calc(95svw-var(--safe-area-inset-left,0rem)-var(--safe-area-inset-right,0rem))]">
				<UserImage
					{...props}
					alt={t("profile_picture")}
					blurHash={image.blurHash}
					className="relative! mx-auto aspect-auto size-auto! max-h-[80vh] rounded-2.5xl object-cover"
					src={image.fullSrc}
				/>
			</DialogContent>
		</Dialog>
	);
};

export default InputImageSet;
