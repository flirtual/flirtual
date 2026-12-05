import {
	AppleIcon,
	DiscordIcon,
	GoogleIcon,
	MetaIcon,
	VRChatIcon
} from "~/components/icons";
import type { IconComponent } from "~/components/icons";
import type { Connection } from "~/generated/api/types.gen";

export type ConnectionType = Connection["type"];

export const ConnectionMetadata: Record<
	ConnectionType,
	{
		name: string;
		Icon: IconComponent;
		color?: string;
		logoColor?: string;
		darkColor?: string;
		darkLogoColor?: string;
	}
> = {
	google: {
		name: "Google",
		Icon: GoogleIcon,
		color: "#dd4b39"
	},
	apple: {
		name: "Apple",
		Icon: AppleIcon,
		color: "#000000",
		logoColor: "#ffffff",
		darkColor: "#ffffff",
		darkLogoColor: "#000000"
	},
	meta: {
		name: "Meta",
		Icon: MetaIcon,
		color: "#0082fb"
	},
	discord: {
		name: "Discord",
		Icon: DiscordIcon,
		color: "#5865f2"
	},
	vrchat: {
		name: "VRChat",
		Icon: VRChatIcon,
		color: "#095d6a"
	}
};
