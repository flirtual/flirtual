import {

	flexRender,
	tableFeatures,
	useTable
} from "@tanstack/react-table";
import type { ColumnDef } from "@tanstack/react-table";
import { Eye, EyeOff, Gavel, Gem, Images, Loader2, Search } from "lucide-react";
import { Suspense, useDeferredValue, useRef, useState } from "react";
import type { FC } from "react";
import { useSearchParams } from "react-router";
import { capitalize } from "remeda";
import { twMerge } from "tailwind-merge";

import type { SearchUsersData } from "@flirtual/api-client";
import { searchUsers } from "@flirtual/api-client";
import {
	searchSortKeys,
	searchTags,
	UserStatuses
} from "~/api/user";
import { Button } from "~/components/button";
import { DateTimeRelative } from "~/components/datetime-relative";
import { InputSelect, InputSwitch, InputText } from "~/components/inputs";
import { Link } from "~/components/link";
import { ModelCard } from "~/components/model-card";
import { SearchImageDialog } from "~/components/profile/dialogs/search-image";
import { ProfileDropdown } from "~/components/profile/dropdown";
import {
	Table,
	TableBody,
	TableCell,
	TableHead,
	TableHeader,
	TableRow
} from "~/components/table";
import { TimeRelative } from "~/components/time-relative";
import {
	MinimalTooltip,
	Tooltip,
	TooltipContent,
	TooltipTrigger
} from "~/components/tooltip";
import { UserThumbnail } from "~/components/user-avatar";
import { useDialog } from "~/hooks/use-dialog";
import { useSession } from "~/hooks/use-session";
import { useUser } from "~/hooks/use-user";
import { useQuery } from "~/query";
import { urls } from "~/urls";

const ColumnDisplayName: FC<{ userId: string }> = ({ userId }) => {
	const user = useUser(userId);
	if (!user) return null;

	return (
		<Link
			className="flex w-fit items-center gap-4"
			href={urls.profile(user)}
		>
			<UserThumbnail user={user} />
			<div className="flex flex-col">
				{user.profile.display_name ? <span className="truncate">{user.profile.display_name }</span> : "-"}
				<span className="truncate text-xs brightness-75">{user.profile?.slug}</span>
			</div>
		</Link>
	);
};

const ColumnEmail: FC<{ userId: string }> = ({ userId }) => {
	const user = useUser(userId);
	if (!user) return null;

	return (
		<MinimalTooltip data-sensitive content={user.email}>
			<div
				className={twMerge(
					"w-[12em] truncate",
					!user.email_confirmed_at && "text-red-500"
				)}
			>
				{user.email}
			</div>
		</MinimalTooltip>
	);
};

const ColumnActiveAt: FC<{ userId: string }> = ({ userId }) => {
	const user = useUser(userId);
	if (!user || !user.exact_active_at || !user.created_at) return null;

	const createdAt = new Date(user.created_at);
	const activeAt = new Date(user.exact_active_at);

	// If the user was created and last active at the same time, then
	// they have never been active, so we don't show a last active time.
	if (createdAt.getTime() === activeAt.getTime()) return <span>-</span>;

	return (
		<MinimalTooltip content={<DateTimeRelative value={user.exact_active_at} />}>
			<span className="whitespace-nowrap">
				<TimeRelative value={user.exact_active_at} />
			</span>
		</MinimalTooltip>
	);
};

const ColumnCreatedAt: FC<{ userId: string }> = ({ userId }) => {
	const user = useUser(userId);
	if (!user || !user.created_at) return null;

	return (
		<MinimalTooltip content={<DateTimeRelative value={user.created_at} />}>
			<span className="whitespace-nowrap">
				<TimeRelative value={user.created_at} />
			</span>
		</MinimalTooltip>
	);
};

const ColumnStatus: FC<{ userId: string }> = ({ userId }) => {
	const user = useUser(userId);
	const VisibilityIcon = user?.status === "visible" ? Eye : EyeOff;

	return (
		<div className="inline-flex gap-2">
			<MinimalTooltip content={capitalize(user?.status || "unavailable").replace("_", " ")}>
				<VisibilityIcon
					className={twMerge(
						"size-5",
						user?.status === "visible"
							? "text-green-500"
							: user?.status === "finished_profile"
								? "text-yellow-500"
								: user?.status === "onboarded"
									? "text-orange-500"
									: "text-red-500"
					)}
				/>
			</MinimalTooltip>
			<MinimalTooltip
				content={
					user?.entitlements?.length
						? user.entitlements.some((entitlement) => entitlement.active)
							? "Active"
							: "Canceled"
						: "No subscription"
				}
			>
				<Gem
					className={twMerge(
						"size-5",
						user?.entitlements?.length
							? user.entitlements.some((entitlement) => entitlement.active)
								? "text-green-500"
								: "text-yellow-500"
							: "opacity-50"
					)}
				/>
			</MinimalTooltip>
			<Tooltip>
				<TooltipTrigger asChild>
					<Gavel
						className={twMerge(
							"size-5",
							user?.banned_at
								? "text-red-500"
								: user?.indef_shadowbanned_at
									? "text-orange-500"
									: user?.payments_banned_at
										? "text-violet-500"
										: user?.warn_shadowbanned_at || user?.auto_shadowbanned_at
											? "text-yellow-500"
											: "opacity-50"
						)}
					/>
				</TooltipTrigger>
				<TooltipContent data-sensitive className="flex flex-col gap-1">
					{user?.banned_at
						? (
								<>
									<span>Banned</span>
									<DateTimeRelative value={user?.banned_at} />
								</>
							)
						: user?.indef_shadowbanned_at
							? (
									<>
										<span>Indefinite Shadowban</span>
										<DateTimeRelative value={user?.indef_shadowbanned_at} />
									</>
								)
							: user?.payments_banned_at
								? (
										<>
											<span>Payments Banned</span>
											<DateTimeRelative value={user?.payments_banned_at} />
										</>
									)
								: user?.warn_shadowbanned_at
									? (
											<>
												<span>Shadowbanned until acknowledged</span>
												<DateTimeRelative value={user.warn_shadowbanned_at} />
											</>
										)
									: user?.auto_shadowbanned_at
										? (
												<>
													<span>Shadowbanned</span>
													<DateTimeRelative value={user.auto_shadowbanned_at} />
												</>
											)
										: (
												<>No bans</>
											)}
				</TooltipContent>
			</Tooltip>
			<ProfileDropdown userId={userId} />
		</div>
	);
};

const features = tableFeatures({});

const columns: Array<ColumnDef<typeof features, { userId: string }>> = [
	{
		id: "displayName",
		header: "Display Name",
		cell: ({ row: { original: { userId } } }) => <ColumnDisplayName userId={userId} />
	},
	{
		id: "email",
		header: "Email",
		cell: ({ row: { original: { userId } } }) => <ColumnEmail userId={userId} />
	},
	{
		id: "activeAt",
		header: "Active",
		cell: ({ row: { original: { userId } } }) => <ColumnActiveAt userId={userId} />
	},
	{
		id: "createdAt",
		header: "Created",
		cell: ({ row: { original: { userId } } }) => <ColumnCreatedAt userId={userId} />
	},
	{
		id: "status",
		header: "Status",
		cell: ({ row: { original: { userId } } }) => <ColumnStatus userId={userId} />
	}
];

const DataTable: FC<{ data: Array<string>; admin: boolean; limit: number; pending?: boolean }> = ({
	data,
	admin,
	limit,
	pending
}) => {
	const table = useTable({
		features,
		data: data.map((userId) => ({ userId })),
		columns: columns.filter((column) => column.id !== "email" || admin)
	});

	return (
		<Table>
			<TableHeader>
				{table.getHeaderGroups().map((headerGroup) => (
					<TableRow key={headerGroup.id}>
						{headerGroup.headers.map((header) => (
							<TableHead key={header.id}>
								{header.isPlaceholder
									? null
									: flexRender(
											header.column.columnDef.header,
											header.getContext()
										)}
							</TableHead>
						))}
					</TableRow>
				))}
			</TableHeader>
			<TableBody className="relative">
				{table.getRowModel().rows?.length
					? (
							<>
								{table.getRowModel().rows.map((row) => (
									<TableRow
										key={row.id}
										className="h-20"
									>
										<Suspense fallback={(
											<TableCell colSpan={row.getAllCells().length}>
												<span className="truncate text-xs brightness-75">
													{row.original.userId}
												</span>
											</TableCell>
										)}
										>
											{row.getAllCells().map((cell) => (
												<TableCell key={cell.id} className="select-children">
													{flexRender(cell.column.columnDef.cell, cell.getContext())}
												</TableCell>
											))}
										</Suspense>
									</TableRow>
								))}
							</>
						)
					: (
							<>
								{Array.from({ length: Math.max(limit, 1) }).map((_, index) => (
								// eslint-disable-next-line react/no-array-index-key
									<TableRow key={index}className="h-20">
										{columns.map((column) => (
											<TableCell key={column.id} />
										))}
									</TableRow>
								))}
								<tr>
									<td className="absolute inset-0 flex items-center justify-center">
										{pending
											? <Loader2 className="size-6 animate-spin" />
											: <span>No results.</span>}
									</td>
								</tr>
							</>
						)}

			</TableBody>
		</Table>
	);
};

type SearchOptions = NonNullable<SearchUsersData["body"]>;

const pageSize = 10;

export const SearchView: React.FC = () => {
	const { user } = useSession();
	const [searchParameters] = useSearchParams();
	const q = searchParameters.get("q") || "";

	const [searchOptions, setSearchOptions] = useState<SearchOptions>({
		search: q,
		tags: [],
		sort: q ? "similarity" : "created_at",
		order: "desc"
	});

	const deferredOptions = useDeferredValue(searchOptions);

	const dialogs = useDialog();
	const fileInputReference = useRef<HTMLInputElement>(null);
	const [dragging, setDragging] = useState(false);

	// Upload an image and show perceptually-matching profiles in a dialog.
	const onImageChange = (file: File) => {
		const dialog = (
			<SearchImageDialog source={{ file }} onClose={() => dialogs.remove(dialog)} />
		);
		dialogs.add(dialog);
		if (fileInputReference.current) fileInputReference.current.value = "";
	};

	const [page, setPage] = useState(1);
	const deferredPage = useDeferredValue(page);

	// Reset page when the search options change.
	const [pagedOptions, setPagedOptions] = useState(deferredOptions);
	if (pagedOptions !== deferredOptions) {
		setPagedOptions(deferredOptions);
		setPage(1);
	}

	const data = useQuery({
		queryKey: ["users", deferredOptions, { page: deferredPage }],
		queryFn: async () => {
			const { data } = await searchUsers({
				body: {
					...deferredOptions,
					status: deferredOptions.status || null,
					limit: pageSize,
					offset: (deferredPage - 1) * pageSize
				}
			});

			return data;
		},
		placeholderData: null,
		staleTime: 0,
		meta: {
			cacheTime: 0
		}
	});
	const pending = !data;

	return (
		<ModelCard
			data-sensitive
			className={twMerge("desktop:max-w-7xl", dragging && "opacity-50")}
			containerProps={{ className: "gap-8 min-h-screen" }}
			title="Search"
			onDragLeave={() => setDragging(false)}
			onDragOver={(event) => {
				event.preventDefault();
				setDragging(true);
			}}
			onDrop={(event) => {
				event.preventDefault();
				setDragging(false);

				const file = [...event.dataTransfer.files].find((file) =>
					file.type.startsWith("image/")
				);
				if (file) onImageChange(file);
			}}
		>
			<div className="flex flex-col gap-4">
				<div className="grid gap-4 wide:grid-cols-2">
					<div className="flex flex-col gap-2">
						<span>Filter</span>
						<div className="grid grid-cols-2 gap-2">
							<div className="col-span-2">
								<InputText
									autoFocus
									Icon={Search}
									placeholder="Search (*: any text   ?: any char   ,: multiple terms)"
									value={searchOptions.search ?? ""}
									onChange={(value) =>
										setSearchOptions((searchOptions) => {
											return {
												...searchOptions,
												sort:
													searchOptions.search === "" && value !== ""
														? "similarity"
														: value === ""
															&& searchOptions.sort === "similarity"
															? "created_at"
															: searchOptions.sort,
												search: value
											};
										})}
								/>
							</div>
							<InputSelect
								optional
								options={UserStatuses.map((status) => ({
									name: status.split("_").map((value) => capitalize(value)).join(" "),
									id: status
								}))}
								placeholder="Any status"
								value={searchOptions.status}
								onChange={(value) =>
									setSearchOptions({
										...searchOptions,
										status: value
									})}
							/>
							<InputSelect
								optional
								options={searchTags.map((tag) => ({
									name: tag.split("_").map((value) => capitalize(value)).join(" "),
									id: tag
								}))}
								placeholder="Any tags"
								value={searchOptions.tags?.[0] || ""}
								onChange={(value) =>
									setSearchOptions({
										...searchOptions,
										tags: value ? [value] : []
									})}
							/>
							<input
								accept="image/*"
								className="hidden"
								ref={fileInputReference}
								type="file"
								onChange={({ currentTarget }) => {
									if (currentTarget.files?.[0]) void onImageChange(currentTarget.files[0]);
								}}
							/>
							<Button
								className="col-span-2"
								Icon={Images}
								size="sm"
								onClick={() => fileInputReference.current?.click()}
							>
								Search by image
							</Button>
						</div>
					</div>
					<div className="flex flex-col gap-2">
						<span>Sort</span>
						<div className="flex items-center gap-2 desktop:flex-col desktop:items-stretch">
							<InputSelect
								options={searchSortKeys.map((sort) => ({
									name: sort.split("_").map((value) => capitalize(value)).join(" "),
									id: sort,
									disabled: sort === "similarity" && searchOptions.search === ""
								}))}
								className="grow"
								value={searchOptions.sort}
								onChange={(value) =>
									setSearchOptions({
										...searchOptions,
										sort: value
									})}
							/>
							<InputSwitch
								className="desktop:w-full"
								no="Ascending"
								value={searchOptions.order === "desc"}
								yes="Descending"
								onChange={(value) =>
									setSearchOptions({
										...searchOptions,
										order: value ? "desc" : "asc"
									})}
							/>
						</div>
					</div>
				</div>
				<DataTable
					admin={user?.tags?.includes("admin") ?? false}
					data={data?.ids ?? []}
					limit={pageSize}
					pending={pending}
				/>
				<div className="flex items-center justify-end gap-2">
					<div className="grow brightness-75">
						<span>
							Page
							{" "}
							{page}
						</span>
					</div>
					<Button
						disabled={page <= 1}
						size="sm"
						onClick={() => setPage(page - 1)}
					>
						Previous
					</Button>
					<Button
						disabled={!data?.has_more}
						size="sm"
						onClick={() => setPage(page + 1)}
					>
						Next
					</Button>
				</div>
			</div>
		</ModelCard>
	);
};
