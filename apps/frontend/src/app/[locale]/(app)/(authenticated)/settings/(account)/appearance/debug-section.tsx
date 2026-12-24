import { Monitor, Moon, Sun } from "lucide-react";
import type { FC } from "react";

import { Rows, Section, Select } from "~/components/debug/fields";
import { SafeAreaDebugControls, useSafeAreaChanged } from "~/components/safe-area/debug-controls";
import { defaultFontSize, fontSizes } from "~/font-size";
import type { FontSize } from "~/font-size";
import { usePreferences } from "~/hooks/use-preferences";
import { useTheme } from "~/hooks/use-theme";

const themes = [
	{ theme: "system", label: "System", Icon: Monitor },
	{ theme: "light", label: "Light", Icon: Sun },
	{ theme: "dark", label: "Dark", Icon: Moon }
] as const;

const ThemeToggle: FC = () => {
	const [, setTheme, { localTheme }] = useTheme();

	return (
		<fieldset className="grid grid-cols-3 rounded-lg bg-white-30 p-0.5 dark:bg-black-60">
			<legend className="sr-only">Theme</legend>
			{themes.map(({ theme, label, Icon }) => (
				<label
					key={theme}
					className="flex h-8 cursor-pointer items-center justify-center gap-1.5 rounded-md has-checked:bg-brand-gradient has-checked:text-white-10 has-focus-visible:focused"
				>
					<input
						name="debug-theme"
						checked={localTheme === theme}
						className="sr-only"
						type="radio"
						value={theme}
						onChange={() => void setTheme(theme)}
					/>
					<Icon className="size-3.5" />
					{label}
				</label>
			))}
		</fieldset>
	);
};

export const AppearanceDebugSection: FC = () => {
	const [fontSize, setFontSize] = usePreferences<FontSize>("font_size", defaultFontSize);
	const safeAreaChanged = useSafeAreaChanged();

	return (
		<Section changed={fontSize !== defaultFontSize || safeAreaChanged} title="Appearance">
			<ThemeToggle />
			<Rows>
				<Select changed={fontSize !== defaultFontSize} label="Text size" value={fontSize} onChange={({ target }) => void setFontSize(Number(target.value) as FontSize)}>
					{fontSizes.map((size) => <option key={size} value={size}>{`${Math.round(size / defaultFontSize * 100)}%`}</option>)}
				</Select>
			</Rows>
			<SafeAreaDebugControls />
		</Section>
	);
};
