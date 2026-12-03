import * as pulumi from "@pulumi/pulumi";

import { fly, flyJson } from "../client.ts";

interface CommandInputs {
	app: string;
	image?: string;
	region?: string;
	command: string;
	environment: Record<string, string>;
}

interface CommandOutputs extends CommandInputs {
	output: string;
}

interface Machine {
	id: string;
	name: string;
	state: string;
}

// Wraps a value in single quotes, so a POSIX shell reads it back unchanged.
export const shellQuote = (value: string) => `'${value.replaceAll("'", `'\\''`)}'`;

// The command runs over SSH rather than as the machine's own process, so its output reaches only
// us and never the app's logs.
async function ssh(app: string, machine: string, { command, environment }: CommandInputs) {
	const assignments = Object.entries(environment).map(
		([key, value]) => `${key}=${shellQuote(value)}`,
	);
	const script = ["env", ...assignments, command].join(" ");

	return fly`ssh console --app ${app} --machine ${machine} --quiet --command ${`sh -c ${shellQuote(script)}`}`;
}

async function runOneOff(inputs: CommandInputs & { image: string; region: string }) {
	const { app, image, region } = inputs;
	const { randomBytes } = await import("node:crypto");
	const name = `pulumi-command-${randomBytes(4).toString("hex")}`;

	await fly`machine run ${image} sleep 3600 --app ${app} --name ${name} --region ${region} --restart no --detach`;

	const machines = await flyJson<Array<Machine>>`machine list --app ${app}`;
	const machine = machines.find((machine) => machine.name === name);
	if (!machine) throw new Error(`Fly started no machine named ${name} in ${app}.`);

	try {
		await fly`machine wait ${machine.id} --app ${app} --state started`;
		return { name, output: await ssh(app, machine.id, inputs) };
	} finally {
		await fly`machine destroy ${machine.id} --app ${app} --force`;
	}
}

async function runOnApp(inputs: CommandInputs) {
	const { app } = inputs;

	const machines = await flyJson<Array<Machine>>`machine list --app ${app}`;
	if (machines.length !== 1)
		throw new Error(
			`"${app}" has ${machines.length} machines; a command without an image needs one.`,
		);
	const [machine] = machines as [Machine];

	if (machine.state !== "started") await fly`machine start ${machine.id} --app ${app}`;
	await fly`machine wait ${machine.id} --app ${app} --state started`;

	return { name: `${app}-${machine.id}`, output: await ssh(app, machine.id, inputs) };
}

function run(inputs: CommandInputs) {
	const { image, region } = inputs;

	if (image === undefined) return runOnApp(inputs);
	if (region === undefined) throw new Error("A command with an image needs a region.");
	return runOneOff({ ...inputs, image, region });
}

export const provider: pulumi.dynamic.ResourceProvider<CommandInputs, CommandOutputs> = {
	// What ran can't be changed; a different command runs anew.
	async diff(_id, olds, news) {
		const replaces = (["app", "image", "region", "command", "environment"] as const).filter(
			(key) => JSON.stringify(olds[key]) !== JSON.stringify(news[key]),
		);

		return { changes: replaces.length > 0, replaces };
	},

	// Named after the machine it ran in.
	async create(inputs) {
		const { name, output } = await run(inputs);

		return { id: name, outs: { ...inputs, output } };
	},
};

export interface CommandArgs {
	app: pulumi.Input<string>;
	// Needs `sleep` and `sh`, which keep the machine up and run the command. Without one, the command
	// runs on the app's only machine, started if it's stopped.
	image?: pulumi.Input<string>;
	region?: pulumi.Input<string>;
	// Run by `sh -c`, with `environment` set.
	command: pulumi.Input<string>;
	environment?: pulumi.Input<Record<string, pulumi.Input<string>>>;
}

// Runs a command once, in a one-off machine of an app's image and private network, or on the app's
// own machine, and keeps what it printed. Changing an input runs it again.
export class Command extends pulumi.dynamic.Resource {
	declare readonly output: pulumi.Output<string>;

	constructor(name: string, args: CommandArgs, options?: pulumi.CustomResourceOptions) {
		super(
			provider,
			name,
			{ ...args, environment: args.environment ?? {}, output: undefined },
			{ ...options, additionalSecretOutputs: ["output", "environment"] },
			"fly",
			"Command",
		);
	}
}
