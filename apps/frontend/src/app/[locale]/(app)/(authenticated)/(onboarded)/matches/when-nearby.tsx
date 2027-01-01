import { Suspense } from "react";
import type { FC, PropsWithChildren, ReactNode } from "react";
import { useInView } from "react-intersection-observer";
import { twMerge } from "tailwind-merge";

import { queryClient, userKey } from "~/query";

interface WhenNearbyProps {
	userId: string;
	reach: string;
	fallback: ReactNode;
}

export const WhenNearby: FC<PropsWithChildren<WhenNearbyProps>> = ({ userId, reach, fallback, children }) => {
	const [reference, nearby] = useInView({ triggerOnce: true });
	const loaded = queryClient.getQueryData(userKey(userId)) !== undefined;

	if (nearby || loaded) return <Suspense fallback={fallback}>{children}</Suspense>;

	return (
		<div className="relative shrink-0">
			{fallback}
			<div className={twMerge("pointer-events-none absolute", reach)} ref={reference} />
		</div>
	);
};
