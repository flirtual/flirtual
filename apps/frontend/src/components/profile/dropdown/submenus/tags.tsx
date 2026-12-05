import type { FC, PropsWithChildren } from "react";

import { addTag, removeTag } from "@flirtual/api-client";
import type { User } from "~/api/user";
import { userTagNames, userTags } from "~/api/user";
import {
	DropdownMenuCheckboxItem,
	DropdownMenuLabel,
	DropdownMenuSeparator,
	DropdownMenuSub,
	DropdownMenuSubContent
} from "~/components/dropdown";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { standingChanged } from "~/moderation";
import { invalidate, sessionKey } from "~/query";

export const ProfileDropdownTagsSubmenu: FC<
	PropsWithChildren<{ user: User }>
> = ({ user, children }) => {
	const session = useSession();
	const toasts = useToast();

	return (
		<DropdownMenuSub>
			{children}
			<DropdownMenuSubContent>
				<DropdownMenuLabel>Profile tags</DropdownMenuLabel>
				<DropdownMenuSeparator />
				{userTags.map((tag) => {
					const active = user.tags?.includes(tag);
					return (
						<DropdownMenuCheckboxItem
							key={tag}
							checked={active}
							onCheckedChange={async () => {
								await (active
									? removeTag({ path: { id: user.id }, body: { tag } })
									: addTag({ path: { id: user.id }, body: { tag } })
								).catch(toasts.addError);

								await standingChanged(user.id);
								if (user.id === session.user.id)
									await invalidate({ queryKey: sessionKey() });
								toasts.add(`${active ? "Removed" : "Added"} ${userTagNames[tag]} tag`);
							}}
						>
							{userTagNames[tag]}
						</DropdownMenuCheckboxItem>
					);
				})}
			</DropdownMenuSubContent>
		</DropdownMenuSub>
	);
};
