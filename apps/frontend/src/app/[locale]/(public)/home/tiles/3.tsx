import { useTranslation } from "react-i18next";
import { withSuspense } from "with-suspense";

import AnimePair from "@flirtual/assets/home/members/anime-pair.jpg?as=metadata";
import CabinCuddle from "@flirtual/assets/home/members/cabin-cuddle.jpg?as=metadata";
import CheekToCheek from "@flirtual/assets/home/members/cheek-to-cheek.jpg?as=metadata";
import ClubDance from "@flirtual/assets/home/members/club-dance.jpg?as=metadata";
import ClubFriends from "@flirtual/assets/home/members/club-friends.jpg?as=metadata";
import CouchTrio from "@flirtual/assets/home/members/couch-trio.jpg?as=metadata";
import FlowerField from "@flirtual/assets/home/members/flower-field.jpg?as=metadata";
import FurryStack from "@flirtual/assets/home/members/furry-stack.jpg?as=metadata";
import LapSit from "@flirtual/assets/home/members/lap-sit.jpg?as=metadata";
import NightHug from "@flirtual/assets/home/members/night-hug.jpg?as=metadata";
import SkyPeaceSigns from "@flirtual/assets/home/members/sky-peace-signs.jpg?as=metadata";
import SnowySelfie from "@flirtual/assets/home/members/snowy-selfie.jpg?as=metadata";
import ThanosSelfie from "@flirtual/assets/home/members/thanos-selfie.jpg?as=metadata";
import WavingPair from "@flirtual/assets/home/members/waving-pair.jpg?as=metadata";
import BrandDazed from "@flirtual/assets/press/dazed.png";
import BrandForbes from "@flirtual/assets/press/forbes.png";
import BrandFutureOfSex from "@flirtual/assets/press/future-of-sex.png";
import BrandiDateAwards from "@flirtual/assets/press/idate-awards.png";
import BrandNewYorkTimes from "@flirtual/assets/press/new-york-times.png";
import BrandRoadToVR from "@flirtual/assets/press/road-to-vr.png";
import BrandSamsung from "@flirtual/assets/press/samsung.png";
import BrandTheNewYorker from "@flirtual/assets/press/the-new-yorker.png";
import BrandToday from "@flirtual/assets/press/today.png";
import BrandVirtualWeekality from "@flirtual/assets/press/virtual-weekality.png";
import { Image } from "~/components/image";
import { press } from "~/features";
import { useUserCount } from "~/hooks/use-user";
import { useMessages } from "~/i18n";

import { Tile, TileAnchor } from ".";
import type { TileProps } from ".";

const images = [
	CheekToCheek,
	CabinCuddle,
	ClubDance,
	ClubFriends,
	NightHug,
	WavingPair,
	AnimePair,
	FlowerField,
	ThanosSelfie,
	CouchTrio,
	SkyPeaceSigns,
	LapSit,
	SnowySelfie,
	FurryStack
];

const brandImages = [
	BrandNewYorkTimes,
	BrandToday,
	BrandForbes,
	BrandTheNewYorker,
	BrandRoadToVR,
	BrandSamsung,
	BrandFutureOfSex,
	BrandDazed,
	BrandVirtualWeekality,
	BrandiDateAwards
];

const Header = withSuspense(() => {
	const { t } = useTranslation();
	const userCount = useUserCount();
	return t("landing_user_count_heading", { userCount });
}, {
	fallback: () => {
		// eslint-disable-next-line react-hooks/rules-of-hooks
		const { t } = useTranslation();
		return t("landing_user_count_heading", { userCount: 100000 }); ;
	}
});

export function Testimonial({ id }: TileProps) {
	const {
		landing_press_outlets: brandNames
	} = useMessages();

	return (
		<Tile id={id} className="flex flex-col overflow-hidden">
			<div className="flex justify-center p-8 desktop:p-16 desktop:py-12">
				<TileAnchor id={id}>
					<span className="font-montserrat text-3xl font-extrabold desktop:text-4xl">
						<Header />
					</span>
				</TileAnchor>
			</div>
			<div className="flex h-[40vh] shrink-0 overflow-x-hidden desktop:tall:h-[50vh]">
				<div className="grid min-w-max grid-cols-2 overflow-y-hidden">
					<div className="flex h-[40vh] animate-scroll-x-screen desktop:tall:h-[50vh]">
						{images.map((image) => (
							<Image
								key={image.src}
								className="h-full w-auto object-cover"
								src={image}
							/>
						))}
					</div>
					<div className="flex h-[40vh] animate-scroll-x-screen desktop:tall:h-[50vh]">
						{images.map((image) => (
							<Image
								key={image.src}
								className="h-full w-auto object-cover"
								src={image}
							/>
						))}
					</div>
				</div>
			</div>
			{press && (
				<div className="relative mx-auto flex max-h-full max-w-wide flex-wrap items-center justify-around gap-8 p-8 before:absolute before:inset-0 before:bg-linear-to-b before:from-transparent before:to-black-80 desktop:h-full desktop:max-w-none desktop:px-16 desktop:py-8 desktop:tall:max-w-wide desktop:tall:before:bg-none">
					{Object.values(brandNames).map((name, index) => (
						<Image
							key={name}
							alt={name}
							className="h-auto w-20 desktop:tall:w-32"
							height={128}
							src={brandImages[index]}
							style={{ transitionDuration: `${index * 10}ms` }}
							width={128}
						/>
					))}
				</div>
			)}
		</Tile>
	);
}
