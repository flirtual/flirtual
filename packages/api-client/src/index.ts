export * from "./errors";
export { client } from "./generated/client.gen";
export * from "./generated/index";

// `T` with the relationships `K` present, as the API sends them when asked to `include` them.
export type Included<T, K extends keyof T> = Omit<T, K> & { [P in K]-?: NonNullable<T[P]> };
