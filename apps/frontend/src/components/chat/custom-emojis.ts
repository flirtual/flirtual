import EmojiBonk from "@flirtual/assets/emoji/bonk.gif";
import EmojiChad from "@flirtual/assets/emoji/chad.png";
import EmojiCool from "@flirtual/assets/emoji/cool.png";
import EmojiCupid from "@flirtual/assets/emoji/cupid.png";
import EmojiDj from "@flirtual/assets/emoji/dj.png";
import EmojiEtto from "@flirtual/assets/emoji/etto.png";
import EmojiEw from "@flirtual/assets/emoji/ew.png";
import EmojiHeadphones from "@flirtual/assets/emoji/headphones.gif";
import EmojiLong from "@flirtual/assets/emoji/long.png";
import EmojiNerd from "@flirtual/assets/emoji/nerd.png";
import EmojiPat from "@flirtual/assets/emoji/pat.gif";
import EmojiPatient from "@flirtual/assets/emoji/patient.png";
import EmojiPride from "@flirtual/assets/emoji/pride.png";
import EmojiRose from "@flirtual/assets/emoji/rose.png";
import EmojiThink from "@flirtual/assets/emoji/think.png";
import EmojiThumbsup from "@flirtual/assets/emoji/thumbsup.png";
import EmojiYonk from "@flirtual/assets/emoji/yonk.png";
import EmojiFlirtual from "@flirtual/assets/icon-color.svg?w=64&h=64&fit=contain&background=transparent&imagetools";
import EmojiDeveloper from "@flirtual/assets/mascot-hardhat.png?w=64&h=64&fit=contain&background=transparent&imagetools";
import { customEmoji } from "~/features";

const emojis: Array<{ name: string; url: string; hidden?: boolean }> = customEmoji
	? [
			{ name: "bonk", url: EmojiBonk },
			{ name: "chad", url: EmojiChad },
			{ name: "cool", url: EmojiCool },
			{ name: "cupid", url: EmojiCupid },
			{ name: "developer", url: EmojiDeveloper },
			{ name: "dj", url: EmojiDj },
			{ name: "etto", url: EmojiEtto },
			{ name: "ew", url: EmojiEw },
			{ name: "flirtual", url: EmojiFlirtual },
			{ name: "headphones", url: EmojiHeadphones },
			{ name: "long", url: EmojiLong },
			{ name: "nerd", url: EmojiNerd },
			{ name: "pat", url: EmojiPat },
			{ name: "patient", url: EmojiPatient },
			{ name: "pride", url: EmojiPride },
			{ name: "rose", url: EmojiRose },
			{ name: "think", url: EmojiThink },
			{ name: "thumbsup", url: EmojiThumbsup },
			{ name: "yonk", url: EmojiYonk }
		]
	: [];

export const customEmojis = Object.fromEntries(
	emojis.map(({ name, url, hidden = false }) => [
		`:${name}:`,
		{
			url,
			hidden
		}
	])
);

export const customEmojiNames: ReadonlySet<string> = new Set(Object.keys(customEmojis));
