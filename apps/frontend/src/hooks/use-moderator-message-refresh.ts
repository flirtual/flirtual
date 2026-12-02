import { useEffect, useEffectEvent } from "react";

const listeners = new Set<() => void>();

export function refreshModeratorMessage() {
	listeners.forEach((listener) => listener());
}

export function useModeratorMessageRefresh(listener: () => void) {
	const onRefresh = useEffectEvent(listener);

	useEffect(() => {
		const refreshListener = () => onRefresh();
		listeners.add(refreshListener);
		return () => void listeners.delete(refreshListener);
	}, []);
}
