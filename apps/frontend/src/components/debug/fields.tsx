import { ChevronDown, RotateCcw } from "lucide-react";
import { useState } from "react";
import type { ComponentProps, FC, PropsWithChildren } from "react";
import { twMerge } from "tailwind-merge";

// A section holding a changed value can't be closed, so nothing is left on out of sight.
export const Section: FC<PropsWithChildren<{ title: string; className?: string; nested?: boolean; changed?: boolean; onReset?: () => void }>> = ({ title, className, nested = false, changed = false, onReset, children }) => {
	const [open, setOpen] = useState(false);

	return (
		<details className={twMerge("border-t border-white-40 dark:border-black-50", nested && "border-t-0")} open={open || changed} onToggle={({ currentTarget }) => setOpen(currentTarget.open)}>
			<summary
				className={twMerge(
					"flex h-10 list-none items-center gap-2 px-3 text-sm font-semibold [&::-webkit-details-marker]:hidden",
					nested && "h-8",
					!changed && "cursor-pointer"
				)}
				onClick={(event) => {
					if (changed) event.preventDefault();
				}}
			>
				<span className="mr-auto">{title}</span>
				{changed && onReset && (
					<button aria-label={`Reset ${title}`} className="-my-1 rounded-sm p-1 focusable hover:text-theme-2" title="Reset" type="button" onClick={onReset}>
						<RotateCcw className="size-3.5" />
					</button>
				)}
				<ChevronDown className={twMerge("size-4 transition-transform motion-reduce:transition-none [[open]>summary>&]:rotate-180", changed && "text-theme-2")} />
			</summary>
			<div className={twMerge("flex flex-col gap-2 px-3 pb-3 text-[13px] font-medium text-black-60 dark:text-white-40", className)}>{children}</div>
		</details>
	);
};

export const Rows: FC<PropsWithChildren> = ({ children }) => (
	<div className="flex flex-col gap-px overflow-hidden rounded-lg">{children}</div>
);

const row = "flex h-9 items-center justify-between gap-3 bg-white-40/70 px-3 dark:bg-black-60/70";

export const Select: FC<{ label: string; changed: boolean } & ComponentProps<"select">> = ({ label, changed, ...props }) => (
	<label className={row} data-changed={changed}>
		<span className="shrink-0">{label}</span>
		<span className="relative flex min-w-0 items-center">
			<select {...props} className="min-w-0 cursor-pointer rounded-sm border-0 bg-transparent bg-none py-0 pr-6 pl-1 text-right text-[13px] focusable in-data-[changed=true]:font-bold dark:scheme-dark" />
			<ChevronDown className="pointer-events-none absolute right-0 size-4" />
		</span>
	</label>
);

export const Toggle: FC<{ label: string; checked: boolean; onChange: (checked: boolean) => void }> = ({ label, checked, onChange }) => (
	<label className={twMerge(row, "cursor-pointer")} data-changed={checked}>
		{label}
		<input
			checked={checked}
			className="size-4.5 cursor-pointer rounded-sm border-0 text-theme-2 focusable not-checked:bg-white-50 dark:not-checked:bg-black-40"
			type="checkbox"
			onChange={({ target }) => onChange(target.checked)}
		/>
	</label>
);
