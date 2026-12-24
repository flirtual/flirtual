// A row of items that scrolls sideways, with arrows toward whatever is scrolled out of sight, on
// Ark's carousel:
//
//   <ScrollRow.Root count={…}>
//     <ScrollRow.Items aria-label={…}>
//       <ScrollRow.Item index={0}>…</ScrollRow.Item>
//     </ScrollRow.Items>
//     <ScrollRow.Previous label={…} />
//     <ScrollRow.Next label={…} />
//   </ScrollRow.Root>

import { Carousel } from "@ark-ui/react/carousel";
import { ChevronLeft, ChevronRight } from "lucide-react";
import type { ComponentProps, FC, ReactNode } from "react";
import { twMerge } from "tailwind-merge";

// Items of their own widths, a few at a time, settling wherever they're let go.
export const Root: FC<{ count: number; className?: string; children: ReactNode }> = ({ count, className, children }) => (
	<Carousel.Root autoSize className={twMerge("relative", className)} padding="1rem" slideCount={count} slidesPerMove={3} snapType="proximity" spacing="0.5rem">
		{children}
	</Carousel.Root>
);

export const Items: FC<ComponentProps<typeof Carousel.ItemGroup>> = ({ className, ...props }) => (
	<Carousel.ItemGroup className={twMerge("[scrollbar-width:none]", className)} {...props} />
);

export const Item: FC<ComponentProps<typeof Carousel.Item>> = (props) => <Carousel.Item {...props} />;

const arrow = "absolute top-1/2 z-10 flex size-9 -translate-y-1/2 items-center justify-center rounded-full bg-black-80/70 text-white-10 shadow-brand-1 backdrop-blur-sm focusable transition-[opacity,visibility] duration-150 ease-out disabled:invisible disabled:opacity-0";

// Shown only while there's more that way.
export const Previous: FC<{ label: string; className?: string }> = ({ label, className }) => (
	<Carousel.PrevTrigger aria-label={label} className={twMerge(arrow, "left-3", className)}>
		<ChevronLeft className="size-5" />
	</Carousel.PrevTrigger>
);

export const Next: FC<{ label: string; className?: string }> = ({ label, className }) => (
	<Carousel.NextTrigger aria-label={label} className={twMerge(arrow, "right-3", className)}>
		<ChevronRight className="size-5" />
	</Carousel.NextTrigger>
);
