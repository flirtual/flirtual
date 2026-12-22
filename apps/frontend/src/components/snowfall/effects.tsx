import { useEffect } from "react";
import type { FC } from "react";
import { createSnowies } from "snowies";

import { useTheme } from "~/hooks/use-theme";

// Snowies makes whatever it matches `position: relative`, which would move a button positioned otherwise.
const primaryButtons = ".group\\/button.bg-brand-gradient:not(.h-8):not(.absolute):not(.fixed):not(.sticky):not([aria-disabled=true])";

const SnowfallEffects: FC = () => {
	const [theme] = useTheme();

	useEffect(() => {
		const snowies = createSnowies({
			preset: "snow-only",
			snow: {
				style: "fine",
				contrasting: false,
				// White flakes stand out far more on a dark background.
				density: theme === "dark" ? 140 : 280,
				zIndex: 1000
			},
			buttonSnow: { enabled: true, mode: "manual", selector: primaryButtons, style: "fluffy" },
			buttonBurst: { enabled: true, selector: primaryButtons },
			toggleButton: false
		});

		return () => snowies.destroy();
	}, [theme]);

	return null;
};

export default SnowfallEffects;
