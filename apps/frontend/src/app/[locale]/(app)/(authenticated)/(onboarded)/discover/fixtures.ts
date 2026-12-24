import { person } from "~/fixtures/people";
import type { Queue, QueueResponse } from "~/matchmaking";

export const prospects = ["momo", "onyx", "lyra", "bun"].map((slug) => person(slug).user.id);

const emptyQueue: Queue = {
	can_undo: false,
	fallback: false,
	limits: null,
	next: [],
	notice: null,
	pending: false,
	previous: null
};

export const queues: Record<string, QueueResponse> = {
	"Sample people": { ...emptyQueue, next: prospects },
	Loading: { ...emptyQueue, pending: true },
	"None left": emptyQueue,
	"Confirm email": { error: "confirm_email" },
	"Finish profile": { error: "finish_profile" }
};
