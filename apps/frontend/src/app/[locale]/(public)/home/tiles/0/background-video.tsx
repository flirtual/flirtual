import { useTranslation } from "react-i18next";

import PosterImage from "@flirtual/assets/home/hero-poster.png";
import VideoMp4 from "@flirtual/assets/home/hero.mp4";
import VideoWebm from "@flirtual/assets/home/hero.webm";
import { Image } from "~/components/image";

export const BackgroundVideo: React.FC = () => {
	const { t } = useTranslation();

	return (
		<video
			autoPlay
			disablePictureInPicture
			disableRemotePlayback
			loop
			muted
			playsInline
			className="absolute top-0 left-0 size-full object-cover brightness-50"
			poster={PosterImage}
		>
			<source src={VideoWebm} type="video/webm; codecs=vp9" />
			<source src={VideoMp4} type="video/mp4" />
			<Image
				priority
				alt={t("landing_dates_alt")}
				src={PosterImage}
			/>
		</video>
	);
};
