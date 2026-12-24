import { describe, expect, it } from "vitest";

import { createOffsetTimeFormatter, fromLocalDateString, millisecondsUntilNextMinute, toLocalDateString } from "./date";

const instant = Date.UTC(2026, 0, 1, 12, 34, 56, 250);

describe("createOffsetTimeFormatter", () => {
	const format = createOffsetTimeFormatter("en-US");
	const formatTime = (instant: number, offsetSeconds: number) => format(instant, offsetSeconds).replace(/\s/gu, " ");

	it("formats the wall-clock time at a positive offset", () => {
		expect(formatTime(instant, 5.5 * 3600)).toBe("6:04 PM");
	});

	it("formats the wall-clock time at a negative offset", () => {
		expect(formatTime(instant, -5 * 3600)).toBe("7:34 AM");
	});

	it("formats UTC itself at offset zero", () => {
		expect(formatTime(instant, 0)).toBe("12:34 PM");
	});

	it("rolls over midnight into the next day's time", () => {
		expect(formatTime(Date.UTC(2026, 0, 1, 23, 30), 14 * 3600)).toBe("1:30 PM");
	});
});

describe("millisecondsUntilNextMinute", () => {
	it("counts down to the start of the next minute", () => {
		expect(millisecondsUntilNextMinute(instant)).toBe(3750);
	});

	it("waits a full minute when already on a minute boundary", () => {
		expect(millisecondsUntilNextMinute(Date.UTC(2026, 0, 1, 12, 35))).toBe(60_000);
	});
});

describe("fromLocalDateString", () => {
	it("reads the day toLocalDateString names, at its start in the device's timezone", () => {
		const date = fromLocalDateString("2000-01-15");

		expect(date && [date.getFullYear(), date.getMonth(), date.getDate(), date.getHours()]).toEqual([2000, 0, 15, 0]);
		expect(date && toLocalDateString(date)).toBe("2000-01-15");
	});

	it("keeps a year under 100", () => {
		expect(fromLocalDateString("0099-12-31")?.getFullYear()).toBe(99);
	});

	it("refuses anything that isn't a calendar day", () => {
		expect(["2001-02-30", "2000-13-01", "2000-01-15T23:00:00.000Z", "01/15/2000", ""].map(fromLocalDateString)).toEqual([null, null, null, null, null]);
	});
});
