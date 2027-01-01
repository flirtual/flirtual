import type { FC, PropsWithChildren } from "react";

import { addUserTag, removeUserTag } from "@flirtual/api-client";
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
			<DropdownMenuSubContent data-sensitive>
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
									? removeUserTag({ path: { user_id: user.id, tag } })
									: addUserTag({ path: { user_id: user.id, tag } })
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
