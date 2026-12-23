export const defaultFontSize = 16;

export const fontSizeNames = {
	12: "tiny",
	13.33: "extra_small",
	14.67: "small",
	[defaultFontSize]: "default_",
	17.33: "large",
	18.67: "extra_large",
	20: "huge"
} as const;

export type FontSize = keyof typeof fontSizeNames;

export const fontSizes = Object.keys(fontSizeNames)
	.map(Number)
	.sort((a, b) => a - b) as Array<FontSize>;
