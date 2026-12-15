import { useEffect, useState } from "react";

// True while `active`, and for at least `duration` after it last turned true.
export function useMinimumDuration(active: boolean, duration: number) {
	const [wasActive, setWasActive] = useState(active);
	const [holding, setHolding] = useState(active);

	if (active !== wasActive) {
		setWasActive(active);
		if (active) setHolding(true);
	}

	useEffect(() => {
		if (!holding) return;

		const timeout = setTimeout(() => setHolding(false), duration);
		return () => clearTimeout(timeout);
	}, [holding, duration]);

	return active || holding;
}
