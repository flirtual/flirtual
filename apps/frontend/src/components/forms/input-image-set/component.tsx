import { captureException } from "@sentry/react-router";
import Compressor from "@uppy/compressor";
import Uppy from "@uppy/core";
import type { UppyFile } from "@uppy/core";
import DropTarget from "@uppy/drop-target";
import ImageEditor from "@uppy/image-editor";
import { Dashboard, DragDrop, StatusBar } from "@uppy/react";
import { ImagePlus } from "lucide-react";
import {
	useCallback,
	useEffect,
	useMemo,
	useRef,
	useState
} from "react";
import type { Dispatch, FC } from "react";
import { useTranslation } from "react-i18next";
import { groupBy } from "remeda";
import { twMerge } from "tailwind-merge";

import { apiErrorCode, createImageUpload } from "@flirtual/api-client";
import type { ProfileImageMetadata } from "~/api/user/profile/images";
import { vrchat } from "~/features";
import { useDevice } from "~/hooks/use-device";
import { useOptionalSession } from "~/hooks/use-session";
import { useTheme } from "~/hooks/use-theme";
import { useToast } from "~/hooks/use-toast";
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
import Recovery from "./recovery";
import ResumableUpload from "./resumable-upload";
import StereoMetadata from "./stereo-metadata";
import StripMetadata from "./strip-metadata";
import VRChatMetadata from "./vrchat-metadata";

import "@uppy/core/dist/style.min.css";
import "@uppy/dashboard/dist/style.min.css";
import "@uppy/image-editor/dist/style.min.css";
import "@uppy/drag-drop/dist/style.min.css";
import "@uppy/status-bar/dist/style.min.css";
import "./index.css";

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

type UppyfileMeta = { id: string; stereo?: boolean; sbs?: boolean; stereoLayout?: string } & Partial<ProfileImageMetadata>;
type UppyfileData = Record<string, unknown>;

type UploadError = { expected?: boolean } & Error;

// Cloudflare Image Resizing rejects images over 100MP.
const maxImagePixels = 100_000_000;

// Images are resized clientside to fit within 2048x2048.
const maxImageDimension = 2048;

const allowedFileTypes = ["image/jpeg", "image/png", "image/gif", "image/webp", "image/heic", "image/heif", ".heic", ".heif", ".mpo", ".jps", ".pns"];

// Browsers don't report MIME types for formats they don't support.
const extensionContentTypes: Record<string, string> = {
	mpo: "image/jpeg",
	jps: "image/jpeg",
	pns: "image/png",
	heic: "image/heic",
	heif: "image/heif"
};

// Smaller resumes better but costs requests, and the server restages its partial
// buffer on each one, so halving this quadruples that traffic.
const uploadChunkSize = 512 * 1024;

export const InputImageSet: FC<InputImageSetProps> = (props) => {
	const { value, onChange, type = "profile", max } = props;

	const authenticated = !!useOptionalSession();
	const [theme] = useTheme();
	const { native, apple } = useDevice();
	const [uppy, setUppy] = useState<Uppy<UppyfileMeta, UppyfileData> | null>(null);
	const [uppyVisible, setUppyVisible] = useState(false);
	const [dragging, setDragging] = useState(false);
	const [fullPreviewId, setFullPreviewId] = useState<string | null>(null);
	const toast = useToast();
	const { t } = useTranslation();
	const uppyLocale = useMemo(() => t("uppy", { returnObjects: true }), [t]);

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

		let uncompressedFileId: string | undefined;
		const logger = {
			debug: () => {},
			warn: (message: unknown) => {
				if (typeof message === "string") {
					uncompressedFileId = /^\[Image Compressor\] Failed to compress (.+):$/.exec(message)?.[1];
					return;
				}

				if (!uncompressedFileId) return;
				const file = uppyInstance.getFile(uncompressedFileId);
				uncompressedFileId = undefined;
				// Removed while it was being compressed, so there is nothing left to compress.
				if (!file) return;

				captureException(message, {
					tags: { stage: "compress" },
					extra: { type: file.type, size: file.size }
				});
			},
			error: (...messages: Array<unknown>) => console.error("[Uppy]", ...messages)
		};

		const uppyInstance = new Uppy<UppyfileMeta, UppyfileData>({
			logger,
			autoProceed: type === "report",
			restrictions: {
				maxNumberOfFiles: 15,
				maxFileSize: 64_000_000,
				allowedFileTypes: type === "profile" ? allowedFileTypes : undefined
			},
			locale: {
				strings: {
					...uppyLocale,
					save: t("save"),
					rotate: t("rotate_90"),
					dropHereOr: native ? t("select_files") : t("report_drop_or_browse"),
					dropPasteFiles: native
						? "%{browseFiles}"
						: t("upload_drop_or_browse", { browseFiles: "%{browseFiles}" }),
					dropPasteImportFiles: native
						? ""
						: t("upload_drop_browse_or_import", { browseFiles: "%{browseFiles}" }),
					browseFiles: native
						? type === "report"
							? t("select_files")
							: t("select_pictures")
						: uppyLocale.browse!
				},
				pluralize: (n) => n === 1 ? 0 : 1
			}
		});

		const uploadTokens = new Map<string, string>();
		const uploadErrors = new Map<string, string>();
		const detachedFiles = new Map<string, Promise<void>>();
		const settledFiles = new Set<string>();

		// Android's photo picker reports a different mtime each read, so Chromium fails
		// the send with ERR_UPLOAD_FILE_CHANGED. An in-memory copy has no mtime.
		const detachFromDisk = async (fileId: string) => {
			const file = uppyInstance.getFile(fileId);
			if (!file || file.data instanceof Blob === false) return;

			try {
				const source = file.data;
				const buffer = await source.arrayBuffer();

				// Stays a File so Compressor can still read a name off it, which it uses
				// to rebuild the extension.
				const data = source instanceof File
					? new File([buffer], source.name, { type: source.type, lastModified: source.lastModified })
					: new Blob([buffer], { type: source.type });

				if (uppyInstance.getFile(fileId))
					uppyInstance.setFileState(fileId, { data, size: data.size });
			}
			catch (reason) {
				captureException(reason, {
					tags: { stage: "detachFromDisk" },
					extra: { type: file.type, size: file.size }
				});

				// Every later step reads it again and would fail the same way.
				if (!uppyInstance.getFile(fileId)) return;
				uppyInstance.removeFile(fileId);
				uppyInstance.info(t("upload_failed"), "error", 5000);
			}
		};

		uppyInstance.on("file-added", (file) => {
			// Change HEIC and MPO content types so Compressor skips them and doesn't
			// strip stereo metadata. The pre-upload processor restores the correct
			// type.
			const extension = file.extension?.toLowerCase() ?? "";
			if (["heic", "heif", "mpo"].includes(extension))
				uppyInstance.setFileState(file.id, { type: "application/octet-stream" });

			detachedFiles.set(file.id, detachFromDisk(file.id));

			if (!file.type?.startsWith("image/")) return;

			void createImageBitmap(file.data)
				.then((bitmap) => {
					const pixels = bitmap.width * bitmap.height;
					bitmap.close();

					if (pixels > maxImagePixels) {
						uppyInstance.removeFile(file.id);
						uppyInstance.info(t("upload_failed"), "error", 5000);
					}
				})
				.catch(() => void 0);
		});

		// Picking the same picture again gives it the same id, and it needs a new upload.
		uppyInstance.on("file-removed", ({ id }) => {
			detachedFiles.delete(id);
			uploadTokens.delete(id);
			uploadErrors.delete(id);
		});

		const reportProgress = (process: (fileIds: Array<string>) => Promise<void>) =>
			async (fileIds: Array<string>) => {
				const each = (emit: (file: UppyFile<UppyfileMeta, UppyfileData>) => void) => {
					for (const fileId of fileIds) {
						const file = uppyInstance.getFile(fileId);
						if (file) emit(file);
					}
				};

				each((file) => uppyInstance.emit("preprocess-progress", file, {
					mode: "indeterminate",
					message: uppyLocale.loading as string
				}));

				await process(fileIds).finally(() => each((file) => uppyInstance.emit("preprocess-complete", file)));
			};

		// First, so a late copy can't overwrite Compressor's output.
		uppyInstance.addPreProcessor(reportProgress(async (fileIds) => {
			await Promise.all(fileIds.map((fileId) => detachedFiles.get(fileId)));
		}));

		if (type === "profile") {
			uppyInstance
				.use(ImageEditor, {
					actions: {
						revert: false,
						rotate: true,
						granularRotate: false,
						flip: false,
						zoomIn: false,
						zoomOut: false,
						cropSquare: false,
						cropWidescreen: false,
						cropWidescreenVertical: false
					},
					cropperOptions: {
						viewMode: 1,
						dragMode: "none",
						aspectRatio: 1,
						guides: false,
						center: false,
						croppedCanvasOptions: {}
					}
				})
				.use(StereoMetadata, {});

			if (vrchat) uppyInstance.use(VRChatMetadata, {});
		}

		uppyInstance
			.use(DropTarget, {
				target: document.body,
				onDrop: () => {
					setUppyVisible(true);
					setDragging(false);
				},
				onDragOver: () => setDragging(true),
				onDragLeave: () => setDragging(false)
			})
			.use(Compressor, {
				maxHeight: maxImageDimension,
				maxWidth: maxImageDimension,
				quality: 0.6
			})
			.use(StripMetadata, {});

		if (!(native && apple)) {
			uppyInstance.use(Recovery, {});
		}

		// Correct content types.
		uppyInstance.addPreProcessor(reportProgress(async (fileIds) => {
			for (const fileId of fileIds) {
				const file = uppyInstance.getFile(fileId);
				const type = file && (extensionContentTypes[file.extension?.toLowerCase() ?? ""]
					?? (file.meta.stereo ? file.meta.type : undefined));
				if (type && file.type !== type)
					uppyInstance.setFileState(fileId, { type, meta: { ...file.meta, type } });
			}
		}));

		const finishUpload = () => {
			// Uppy reports completion even when a retry found nothing to retry.
			if (settledFiles.size === 0) return;

			const [message] = [...uploadErrors.values()];
			if (message) toastReference.current.add({ type: "error", value: message });

			uppyInstance.removeFiles([...settledFiles]);

			for (const fileId of settledFiles) {
				detachedFiles.delete(fileId);
				uploadTokens.delete(fileId);
				uploadErrors.delete(fileId);
			}

			settledFiles.clear();
			setUppyVisible(false);
		};

		// Last, so the corrected content type is what tus sends as metadata.
		uppyInstance.addPreProcessor(reportProgress(async (fileIds) => {
			try {
				await Promise.all(fileIds.map(async (fileId) => {
					const file = uppyInstance.getFile(fileId);
					if (!file || uploadTokens.has(fileId)) return;

					try {
						const { data: { id, upload_url: uploadUrl, upload_token: uploadToken } } = await createImageUpload();

						// Removed while we waited.
						if (!uppyInstance.getFile(fileId)) return;

						uploadTokens.set(fileId, uploadToken);
						uppyInstance.setFileState(fileId, {
							// `id` becomes the object key, `stereoLayout` its metadata.
							meta: {
								...file.meta,
								id,
								...(file.meta.sbs === true ? { stereoLayout: "sbs" } : {})
							},
							tus: { endpoint: uploadUrl }
						});
					}
					catch (reason) {
						const code = apiErrorCode(reason);
						if (code) {
							const key = `errors.${code}` as any;
							const translated = t(key);

							if (translated !== key) {
								const refusal: UploadError = new Error(translated);
								refusal.expected = true;

								throw refusal;
							}
						}

						throw new Error(t("upload_failed"));
					}
				}));
			}
			catch (reason) {
				const { message } = reason as Error;

				// Uppy only reports "upload failed" here, keeping why behind an alert().
				uppyInstance.info(message, "error", 5000);

				// A failed hook marks nothing as errored: retry would then collect no
				// files and report itself complete, and every attempt after the first
				// skips the branch that records the failure, leaving no retry button.
				uppyInstance.setState({ error: message });

				for (const fileId of fileIds) {
					if (uppyInstance.getFile(fileId))
						uppyInstance.setFileState(fileId, { error: message });
				}

				throw reason;
			}
		}));

		uppyInstance.use(ResumableUpload, {
			limit: 15,
			chunkSize: uploadChunkSize,
			// Only what the server reads; the rest of our meta stays off the wire.
			allowedMetaFields: ["id", "stereoLayout", "name", "type"],
			removeFingerprintOnSuccess: true,
			headers: (file) => ({ authorization: `Bearer ${uploadTokens.get(file.id) ?? ""}` })
		})
			.on("upload-success", (file) => {
				if (!file) return;

				settledFiles.add(file.id);
				uploadErrors.delete(file.id);

				handleUploadSuccess(file.meta);
			})
			.on("upload-error", (file, error: UploadError) => {
				if (!file) return;

				// tus already retried from the server's offset, so this is terminal.
				settledFiles.add(file.id);
				// Ours are translated; tus describes the request and response, down to a whole page of HTML.
				uploadErrors.set(file.id, error.expected ? error.message : t("upload_failed"));

				if (!error.expected) captureException(error);
			})
			.on("complete", finishUpload);

		setUppy(uppyInstance);

		return () => uppyInstance.destroy();
	}, [authenticated, handleUploadSuccess, type, native, apple, t, uppyLocale]);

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
											dragging && "animate-pulse"
										)}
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
	image: ImageSetValue;
	onOpenChange: Dispatch<boolean>;
}> = ({ image, onOpenChange }) => {
	const { t } = useTranslation();

	return (
		<Dialog open onOpenChange={onOpenChange}>
			<DialogContent className="pointer-events-none w-fit overflow-hidden p-0 desktop:max-w-[calc(95svw-var(--safe-area-inset-left,0rem)-var(--safe-area-inset-right,0rem))]">
				<UserImage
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
