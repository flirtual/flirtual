import { captureException } from "@sentry/react-router";
import Compressor from "@uppy/compressor";
import Uppy from "@uppy/core";
import type { UppyFile } from "@uppy/core";
import DropTarget from "@uppy/drop-target";
import type { TFunction } from "i18next";

import { apiErrorCode, createImageUpload } from "@flirtual/api-client";
import type { ProfileImageMetadata } from "~/api/user/profile/images";
import { vrchat } from "~/features";

import { allowedFileTypes } from "./file-types";
import PhotoEditor from "./photo-editor";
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

export { Dashboard, DragDrop, StatusBar } from "@uppy/react";

export type UppyfileMeta = { id: string; stereo?: boolean; sbs?: boolean; stereoLayout?: string } & Partial<ProfileImageMetadata>;
export type UppyfileData = Record<string, unknown>;

type UploadError = { expected?: boolean } & Error;

// Cloudflare Image Resizing rejects images over 100MP.
const maxImagePixels = 100_000_000;

// Images are resized clientside to fit within 2048x2048.
const maxImageDimension = 2048;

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

export interface UploaderOptions {
	type: "profile" | "report";
	native: boolean;
	apple: boolean;
	t: TFunction;
	onUpload: (meta: UppyfileMeta) => void;
	onError: (message: string) => void;
	onVisible: (visible: boolean) => void;
	onDragging: (dragging: boolean) => void;
}

export function createUploader({ type, native, apple, t, onUpload, onError, onVisible, onDragging }: UploaderOptions) {
	const uppyLocale = t("uppy", { returnObjects: true });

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
				extra: {
					type: file.type,
					size: file.size,
					lastModified: file.data instanceof File ? new Date(file.data.lastModified).toISOString() : undefined
				}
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

	// First, so a late copy or crop can't overwrite Compressor's output.
	uppyInstance.addPreProcessor(reportProgress(async (fileIds) => {
		const crops = uppyInstance.getPlugin<PhotoEditor>("ImageEditor")?.saving;
		await Promise.all(fileIds.flatMap((fileId) => [detachedFiles.get(fileId), crops?.get(fileId)]));
	}));

	if (type === "profile") {
		uppyInstance
			.use(PhotoEditor, {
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
				onVisible(true);
				onDragging(false);
			},
			onDragOver: () => onDragging(true),
			onDragLeave: () => onDragging(false)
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
		if (message) onError(message);

		uppyInstance.removeFiles([...settledFiles]);

		for (const fileId of settledFiles) {
			detachedFiles.delete(fileId);
			uploadTokens.delete(fileId);
			uploadErrors.delete(fileId);
		}

		settledFiles.clear();
		onVisible(false);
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

			onUpload(file.meta);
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

	return uppyInstance;
}
