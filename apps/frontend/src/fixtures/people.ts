import invariant from "tiny-invariant";

import type { User } from "~/api/user";
import type { Profile } from "~/api/user/profile";
import { holdData } from "~/components/debug/hold-query";
import { userKey } from "~/query";

type PersonFile = { age: number } & Pick<
	Profile,
	"biography" | "country" | "display_name" | "games" | "genders" | "interests" | "languages" | "monopoly" | "platforms" | "relationship_types"
>;

// Each person is a JSON file and the photo beside it, cropped from the landing page's photos
// (packages/assets/home/members).
const files = import.meta.glob<PersonFile>("./people/*.json", { eager: true, import: "default" });
const photos = import.meta.glob<string>("./people/*.jpg", { eager: true, import: "default", query: "?imagetools" });
const blurredPhotos = import.meta.glob<string>("./people/*.jpg", { eager: true, import: "default", query: "?w=64&blur=6&imagetools" });
const blurHashes = import.meta.glob<string>("./people/*.jpg", { eager: true, import: "default", query: "?as=blurhash&imagetools" });

const people = new Map(Object.entries(files).map(([path, { age, ...profile }]) => {
	const slug = path.slice("./people/".length, -".json".length);
	const photoPath = `./people/${slug}.jpg`;
	const photo = photos[photoPath];
	const blurredPhoto = blurredPhotos[photoPath];
	const blurHash = blurHashes[photoPath];
	invariant(photo && blurredPhoto && blurHash, `${path} needs a photo at ${photoPath}`);

	const id = `fixture-${slug}`;

	const user: User = {
		id,
		age,
		active_at: new Date().toISOString(),
		connections: [],
		preferences: null,
		status: "visible",
		tags: [],
		talkjs_id: id,
		profile: {
			...profile,
			user_id: id,
			slug: id,
			new: false,
			color_1: null,
			color_2: null,
			custom_interests: [],
			images: [{
				id,
				profile_id: id,
				order: 0,
				blur_hash: blurHash,
				external_id: null,
				original_file: slug,
				spatial_id: null,
				world_id: null,
				world_name: null,
				url: photo
			}],
			playlist: null,
			preferences: { agemin: null, agemax: null, genders: [], kinks: [], profile_id: id },
			prompts: [],
			vrchat_name: null
		}
	};

	return [slug, { user, photo, blurredPhoto }];
}));

// Someone by their file's name.
export function person(slug: string) {
	const found = people.get(slug);
	invariant(found, `No one in src/fixtures/people is called ${slug}`);
	return found;
}

// Lets the app load everyone here as it would a real person.
export function holdPeople() {
	const releases = [...people.values()].map(({ user }) => holdData(userKey(user.id), user));
	return () => releases.forEach((release) => release());
}
