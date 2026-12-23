import { ChevronDown } from "lucide-react";
import type { ComponentProps, FC, PropsWithChildren } from "react";
import { twMerge } from "tailwind-merge";

export const Section: FC<PropsWithChildren<{ title: string; className?: string }>> = ({ title, className, children }) => (
	<details className="group border-t border-white-40 dark:border-black-50">
		<summary className="flex h-10 cursor-pointer list-none items-center justify-between px-3 text-sm font-semibold [&::-webkit-details-marker]:hidden">
			{title}
			<ChevronDown className="size-4 transition-transform group-open:rotate-180 motion-reduce:transition-none" />
		</summary>
		<div className={twMerge("flex flex-col gap-2 px-3 pb-3 text-[13px] font-medium text-black-60 dark:text-white-40", className)}>{children}</div>
	</details>
);

export const Rows: FC<PropsWithChildren> = ({ children }) => (
	<div className="flex flex-col gap-px overflow-hidden rounded-lg">{children}</div>
);

const row = "flex h-9 items-center justify-between gap-3 bg-white-30 px-3 dark:bg-black-60";

export const Select: FC<{ label: string } & ComponentProps<"select">> = ({ label, ...props }) => (
	<label className={row}>
		<span className="shrink-0">{label}</span>
		<span className="relative flex min-w-0 items-center">
			<select {...props} className="min-w-0 cursor-pointer rounded-sm border-0 bg-transparent bg-none py-0 pr-6 pl-1 text-right text-[13px] focusable dark:scheme-dark" />
			<ChevronDown className="pointer-events-none absolute right-0 size-4" />
		</span>
	</label>
);

export const Toggle: FC<{ label: string; checked: boolean; onChange: (checked: boolean) => void }> = ({ label, checked, onChange }) => (
	<label className={twMerge(row, "cursor-pointer")}>
		{label}
		<input
			checked={checked}
			className="size-4.5 cursor-pointer rounded-sm border-0 text-theme-2 focusable not-checked:bg-white-50 dark:not-checked:bg-black-40"
			type="checkbox"
			onChange={({ target }) => onChange(target.checked)}
		/>
	</label>
);
