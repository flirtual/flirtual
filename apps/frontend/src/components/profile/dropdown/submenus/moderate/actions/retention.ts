import { toLocalDateString } from "~/date";

export function defaultRetention(): Date {
	const date = new Date();
	date.setDate(date.getDate() + 90);
	return date;
}

export function retainedUntil(date: Date): string {
	return `${toLocalDateString(date)}T23:59:59Z`;
}

export function formatRetention(value: string, locale: string): string {
	return new Intl.DateTimeFormat(locale, { dateStyle: "long", timeZone: "UTC" }).format(new Date(value));
}

export function minimumRetention(): Date {
	const date = new Date();
	date.setDate(date.getDate() + 1);
	return date;
}

export function isRetained(user: { retained_until?: string | null }): boolean {
	return !!user.retained_until && new Date(user.retained_until) > new Date();
}
