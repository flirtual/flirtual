import { captureException } from "@sentry/react-router";
import { BasePlugin } from "@uppy/core";
import type { Body, DefinePluginOpts, Meta, PluginOpts, Uppy } from "@uppy/core";

import { stripImageMetadata } from "./image-metadata";

interface StripMetadataOptions {}

type Options = DefinePluginOpts<StripMetadataOptions, keyof StripMetadataOptions>;

export default class StripMetadata<M extends Meta, B extends Body> extends BasePlugin<Options, M, B> {
	public constructor(uppy: Uppy<M, B>, options: PluginOpts) {
		super(uppy, options);
		this.id = options.id || "StripMetadata";
		this.type = "modifier";
	}

	public processFiles = async (fileIDs: Array<string>): Promise<void> => {
		await Promise.all(fileIDs.map(async (fileID) => {
			const file = this.uppy.getFile(fileID);
			if (!file || !(file.data instanceof Blob)) return;

			try {
				const source = file.data;
				const bytes = new Uint8Array(await source.arrayBuffer());
				const stripped = stripImageMetadata(bytes, { stereo: file.meta.stereo === true });
				if (stripped === bytes) return;

				const data = source instanceof File
					? new File([stripped], source.name, { type: source.type, lastModified: source.lastModified })
					: new Blob([stripped], { type: source.type });

				if (this.uppy.getFile(fileID)) this.uppy.setFileState(fileID, { data, size: data.size });
			}
			catch (reason) {
				captureException(reason, { tags: { stage: "stripMetadata" } });
			}
		}));
	};

	public install(): void {
		this.uppy.addPreProcessor(this.processFiles);
	}

	public uninstall(): void {
		this.uppy.removePreProcessor(this.processFiles);
	}
}
