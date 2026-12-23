export const unchanged = "Unchanged";

export const select = <const T extends string>(...options: Array<T>) => ({ type: "select" as const, options: [unchanged, ...options], default: unchanged });

export const action = { type: "action" as const };

export const panel = (id: string) => ({ id: `debug-${id}`, persist: { presets: false }, defaultCollapsed: true });
