import { processImage } from "./process-image";

const undecodable = 9516;

function isUndecodable(reason: unknown): boolean {
	return reason instanceof Error && "code" in reason && reason.code === undecodable;
}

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
			if (isUndecodable(reason)) return message.ack();

			message.retry({ delaySeconds: Math.round(2 ** attempts * (0.75 + Math.random() / 2)) });
		}
	}));
};
