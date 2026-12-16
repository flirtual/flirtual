import {

	useCallback,
	useEffect,
	useRef
} from "react";
import type { ComponentProps, EventHandler, FC, FocusEvent, KeyboardEvent, MouseEvent, ReactNode, SyntheticEvent } from "react";
import { useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";

import { useScrollIndicator } from "~/hooks/use-scroll-indicator";

import { InlineLink } from "../inline-link";
import { ScrollIndicator } from "../scroll-indicator";
import { Tooltip, TooltipContent, TooltipTrigger } from "../tooltip";

export interface InputSelectOption<K> {
	key: K;
	label: string;
	example?: string | null;
	definition?: string | null;
	definitionLink?: string | null;
	active?: boolean;
	suffix?: ReactNode;
}

export type InputOptionEvent<
	T extends SyntheticEvent<any>,
	K
> = {
	option: InputSelectOption<K>;
} & T;

export interface OptionItemProps<K> {
	option: InputSelectOption<K>;
	elementProps: {
		"data-key": K;
		"data-name": string;
		"data-active": boolean;
		onClick: EventHandler<MouseEvent<HTMLButtonElement>>;
		onFocus: EventHandler<FocusEvent<HTMLButtonElement>>;
		onMouseDown: EventHandler<MouseEvent<HTMLButtonElement>>;
	};
}

export type InputOptionWindowProps<K> = {
	options: Array<InputSelectOption<K>>;
	OptionItem?: FC<OptionItemProps<K>>;
	scrollIndicators?: boolean;
	onOptionClick?: EventHandler<
		InputOptionEvent<MouseEvent<HTMLButtonElement>, K>
	>;
	onOptionFocus?: EventHandler<
		InputOptionEvent<FocusEvent<HTMLButtonElement>, K>
	>;
} & Omit<
	ComponentProps<"div">,
	"onChange"
>;

function getOptionElements(root: HTMLElement): Array<HTMLElement> {
	return [...root.querySelectorAll<HTMLElement>("*[data-key]")];
}

function focusElementByKeydown({
	code,
	currentTarget
}: KeyboardEvent<HTMLDivElement>) {
	if (!code.startsWith("Key")) return;
	const key = code.slice(3).toLowerCase();
	const elements = currentTarget.querySelectorAll("*[data-key]");

	for (const element of elements) {
		if (
			!(element instanceof HTMLElement)
			|| !element.dataset.name?.toLowerCase().startsWith(key)
		)
			continue;

		element.focus({});
		return element;
	}
}

export const DefaultOptionItem: FC<OptionItemProps<unknown>> = (props) => {
	const { option, elementProps } = props;
	const { t } = useTranslation();

	return (
		<div
			className={twMerge(
				"flex items-center",
				option.active
					? "bg-brand-gradient text-white-20"
					: "text-black-70 dark:text-white-20 hocus-within:bg-white-40 dark:hocus-within:bg-black-80/50 dark:hocus-within:text-white-20"
			)}
		>
			<Tooltip touchable={false}>
				<TooltipTrigger asChild>
					<button
						{...elementProps}
						className="grow px-4 py-2 text-left focus:outline-hidden hocus:outline-hidden"
						type="button"
					>
						<span className="font-nunito text-lg">
							{option.label}
							{option.example && (
								<span className="opacity-70">{` ${option.example}`}</span>
							)}
						</span>
					</button>
				</TooltipTrigger>
				{(option.definition || option.definitionLink) && (
					<TooltipContent align="start">
						{option.definition}
						{" "}
						{option.definitionLink && (
							<InlineLink
								className="pointer-events-auto"
								href={option.definitionLink}
								onMouseDown={(event) => event.preventDefault()}
							>
								{t("learn_more")}
							</InlineLink>
						)}
					</TooltipContent>
				)}
			</Tooltip>
			{option.suffix && <div className="shrink-0 pr-4">{option.suffix}</div>}
		</div>
	);
};

export function InputOptionWindow(props: InputOptionWindowProps<unknown>) {
	const {
		options,
		onOptionClick,
		onOptionFocus,
		OptionItem = DefaultOptionItem,
		scrollIndicators = true,
		className,
		onFocusCapture,
		onKeyDown,
		ref: forwardedReference,
		...elementProps
	} = props;
	const optionsReference = useRef<HTMLDivElement>(null);

	// macOS Safari focuses the nearest tabindex ancestor (the viewport) on
	// mousedown instead of the clicked option. We distinguish from
	// keyboard/programmatic focus then preventDefault, otherwise the mouseup
	// lands on a different option and the click doesn't fire.
	const pointerReference = useRef(false);

	const { ref: indicatorReference, up, down, element }
		= useScrollIndicator<HTMLDivElement>();

	const setScrollElement = useCallback(
		(node: HTMLDivElement | null) => {
			indicatorReference(node);

			if (typeof forwardedReference === "function") forwardedReference(node);
			else if (forwardedReference) forwardedReference.current = node;
		},
		[indicatorReference, forwardedReference]
	);

	const focusOption = useCallback((target: -1 | 0 | 1) => {
		const { current: root } = optionsReference;
		if (!root) return;

		const elements = getOptionElements(root);
		if (elements.length === 0) return;

		const current = document.activeElement instanceof HTMLElement
			? elements.indexOf(document.activeElement)
			: -1;

		if (current === -1 || target === 0) {
			(
				elements.find((element) => element.dataset.active === "true")
				?? elements[0]
			)?.focus();
			return;
		}

		elements[
			(current + target + elements.length) % elements.length
		]?.focus();
	}, []);

	useEffect(() => {
		const { current: root } = optionsReference;
		if (!root) return;

		const activeElement = root.querySelector("*[data-active=true]");
		if (!activeElement || !(activeElement instanceof HTMLElement)) return;

		activeElement.focus({});
	}, []);

	return (
		<div
			{...elementProps}
			className={twMerge(
				"relative flex w-fit min-w-full rounded-xl bg-white-20 shadow-brand-1 focusable-within dark:bg-black-60",
				className
			)}
		>
			<div className="relative flex w-full overflow-hidden [border-radius:inherit] [corner-shape:inherit]">
				{scrollIndicators && (
					<ScrollIndicator side="up" target={element} visible={up} />
				)}
				<div
					className="flex max-h-(--overlay-max-height,min(28rem,60svh)) w-full overflow-x-hidden overflow-y-scroll"
					ref={setScrollElement}
					tabIndex={-1}
					onFocusCapture={(event) => {
						onFocusCapture?.(event);

						if (event.currentTarget !== event.target) return;
						if (pointerReference.current) {
							pointerReference.current = false;
							return;
						}

						focusOption(0);
					}}
					onKeyDown={(event) => {
						onKeyDown?.(event);
						focusElementByKeydown(event);

						switch (event.key) {
							case "ArrowUp": {
								event.preventDefault();
								focusOption(-1);
								return;
							}
							case "ArrowDown": {
								event.preventDefault();
								focusOption(1);
							}
						}
					}}
					onPointerCancel={() => {
						pointerReference.current = false;
					}}
					onPointerDownCapture={() => {
						pointerReference.current = true;
					}}
					onPointerUpCapture={() => {
						pointerReference.current = false;
					}}
				>
					<div className="flex w-full flex-col" ref={optionsReference}>
						{options.map((option) => {
							if (!option.key) return null;

							return (
								<OptionItem
									key={option.key as any}
									elementProps={{
										"data-active": option.active ?? false,
										"data-key": option.key,
										"data-name": option.label,
										onClick: (event) =>
											onOptionClick?.(Object.assign(event, { option })),
										onFocus: (event) =>
											onOptionFocus?.(Object.assign(event, { option })),
										onMouseDown: (event) => event.preventDefault() // macOS Safari fix
									}}
									option={option}
								/>
							);
						})}
					</div>
				</div>
				{scrollIndicators && (
					<ScrollIndicator side="down" target={element} visible={down} />
				)}
			</div>
		</div>
	);
}
