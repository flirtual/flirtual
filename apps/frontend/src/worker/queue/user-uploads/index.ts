import { processImage } from "./process-image";

export const queue: ExportedHandler<Env, {
	bucket: string;
	object: {
		key: string;
	};
}>["queue"] = async ({ messages }) => {
	await Promise.all(messages.map(async (message) => {
		const { body, attempts } = message;

		// Resumable uploads stage partial data as its own object, ignore.
		if (body.object.key.startsWith("temporary/")) return message.ack();

		try {
			await processImage(body.object.key);
			message.ack();
		}
		catch (reason) {
			console.error(reason);
			message.retry({ delaySeconds: Math.round(2 ** attempts * (0.75 + Math.random() / 2)) });
		}
	}));
};
