// A row of items that scrolls sideways, with arrows toward whatever is scrolled out of sight:
//
//   <ScrollRow.Root>
//     <ScrollRow.Items>…</ScrollRow.Items>
//     <ScrollRow.Previous label={…} />
//     <ScrollRow.Next label={…} />
//   </ScrollRow.Root>
//
// The browser alone scrolls it, without snapping, so a flick keeps its momentum.

import { ChevronLeft, ChevronRight } from "lucide-react";
import { createContext, use, useMemo, useRef } from "react";
import type { FC, ReactNode, RefObject } from "react";
import { useInView } from "react-intersection-observer";
import { twMerge } from "tailwind-merge";
import invariant from "tiny-invariant";

interface ScrollRowContext {
	viewport: RefObject<HTMLDivElement | null>;
	start: (element: Element | null) => void;
	end: (element: Element | null) => void;
	atStart: boolean;
	atEnd: boolean;
}

const Context = createContext<ScrollRowContext | null>(null);

function useScrollRow() {
	const context = use(Context);
	invariant(context, "Use the parts of a scroll row inside its Root");
	return context;
}

export const Root: FC<{ className?: string; children: ReactNode }> = ({ className, children }) => {
	const viewport = useRef<HTMLDivElement>(null);
	const [start, atStart] = useInView({ initialInView: true });
	const [end, atEnd] = useInView({ initialInView: true });

	const context = useMemo(() => ({ viewport, start, end, atStart, atEnd }), [start, end, atStart, atEnd]);

	return (
		<Context value={context}>
			<div className={twMerge("relative", className)}>{children}</div>
		</Context>
	);
};

export const Items: FC<{ className?: string; children: ReactNode }> = ({ className, children }) => {
	const { viewport, start, end } = useScrollRow();

	return (
		<div className="[scrollbar-width:none] overflow-x-auto overscroll-x-contain" ref={viewport}>
			<div className={twMerge("relative flex w-max min-w-full gap-2 px-4", className)}>
				{children}
				<div className="pointer-events-none absolute inset-y-0 left-0 w-px" ref={start} />
				<div className="pointer-events-none absolute inset-y-0 right-0 w-px" ref={end} />
			</div>
		</div>
	);
};

const arrow = "absolute top-1/2 z-10 flex size-9 -translate-y-1/2 items-center justify-center rounded-full bg-black-80/70 text-white-10 shadow-brand-1 backdrop-blur-sm focusable transition-[opacity,visibility] duration-150 ease-out disabled:invisible disabled:opacity-0";

// Most of what's in sight, so the last of it stays as a landmark.
function scroll({ current }: RefObject<HTMLDivElement | null>, direction: -1 | 1) {
	current?.scrollBy({ left: direction * current.clientWidth * 0.75, behavior: "smooth" });
}

// Shown only while there's more that way.
export const Previous: FC<{ label: string; className?: string }> = ({ label, className }) => {
	const { viewport, atStart } = useScrollRow();

	return (
		<button aria-label={label} className={twMerge(arrow, "left-3", className)} disabled={atStart} type="button" onClick={() => scroll(viewport, -1)}>
			<ChevronLeft className="size-5" />
		</button>
	);
};

export const Next: FC<{ label: string; className?: string }> = ({ label, className }) => {
	const { viewport, atEnd } = useScrollRow();

	return (
		<button aria-label={label} className={twMerge(arrow, "right-3", className)} disabled={atEnd} type="button" onClick={() => scroll(viewport, 1)}>
			<ChevronRight className="size-5" />
		</button>
	);
};
