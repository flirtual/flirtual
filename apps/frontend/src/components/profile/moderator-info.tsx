import { queryOptions, useSuspenseQueries } from "@tanstack/react-query";
import { Eye, EyeOff, Headset } from "lucide-react";
import { Suspense, useMemo } from "react";
import type { FC } from "react";
import { capitalize } from "remeda";
import { twMerge } from "tailwind-merge";

import type { AgeVerification, Entitlement } from "@flirtual/api-client";
import type { User } from "~/api/user";
import { ConnectionMetadata } from "~/connections";
import type { ConnectionType } from "~/connections";
import { byId, gendersOptions, languagesOptions } from "~/data";
import { useDialog } from "~/hooks/use-dialog";
import { useMountTime } from "~/hooks/use-mount-time";
import { usePlans } from "~/hooks/use-plans";
import { usePreferences } from "~/hooks/use-preferences";
import { useOptionalSession } from "~/hooks/use-session";
import { useActiveEntitlements, useUser } from "~/hooks/use-user";
import { useLocale } from "~/i18n";
import { intlLocale } from "~/i18n/languages";
import { urls } from "~/urls";

import { CopyClick } from "../copy-click";
import { DateTimeRelative } from "../datetime-relative";
import { InlineLink } from "../inline-link";
import { Link } from "../link";
import { ModeratorNoteDialog } from "./dialogs/moderator-note";
import { ProfileModerationHistory } from "./moderation-history";
import { getCountryName } from "./pill/country";

function stripTimestamps(note?: string | null): string {
	if (!note) return "None";

	const lines = note.split("\n");
	const filteredLines = lines.filter((line) =>
		!/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} /.test(line.trim())
	);

	return filteredLines.join("\n").trim() || "None";
}

const ageVerificationProviders: Array<AgeVerification["provider"]> = ["yoti", "android", "apple"];

const ageVerificationLabels: Record<AgeVerification["provider"], string> = {
	yoti: "Yoti age verification",
	android: "Google age range",
	apple: "Apple age range"
};

const platformLabels: Record<string, string> = {
	web: "Web",
	ios: "iOS",
	android: "Android",
	vision: "visionOS"
};

const storeLabels: Record<Entitlement["store"], string> = {
	app_store: "App Store",
	chargebee: "Chargebee",
	play_store: "Play Store",
	promotional: "Promotional",
	stripe: "Stripe"
};

const authConnectionTypes: Array<ConnectionType> = ["google", "apple"];

const loginMethodLabels: Record<string, string> = {
	password: "Password",
	passkey: "Passkey",
	magic: "Magic link",
	password_reset: "Password reset",
	email_confirmation: "Email confirmation",
	transfer: "Session transfer"
};

function loginMethodLabel(method: string): string {
	return loginMethodLabels[method]
		?? ConnectionMetadata[method as ConnectionType]?.name
		?? method;
}

type UserAgeVerification = NonNullable<User["age_verifications"]>[number];

function adult({ age_lower, age_upper }: UserAgeVerification): boolean {
	if (age_upper != null && age_upper < 18) return false;
	return (age_lower ?? 18) >= 18;
}

function formatAgeRange({ age_lower, age_upper }: UserAgeVerification): string {
	if (age_lower != null && age_upper != null)
		return age_lower === age_upper ? String(age_lower) : `${age_lower}-${age_upper}`;
	if (age_lower != null) return `${age_lower}+`;
	if (age_upper != null) return `under ${age_upper + 1}`;
	return "18+";
}

function formatAgeVerificationMethod({ method, declaration }: UserAgeVerification): string | null {
	const value = method ?? declaration;
	return value ? `${value} ` : null;
}

// The plans someone's active entitlements are for, and the stores they came from.
const PremiumPlans: FC<{ userId: string }> = ({ userId }) => {
	const plans = usePlans();
	const entitlements = useActiveEntitlements(userId);

	return entitlements
		?.map((entitlement) => {
			const plan = plans.find(({ id }) => id === entitlement.plan_id);
			return `${plan?.name ?? entitlement.plan_id} (${storeLabels[entitlement.store]})`;
		})
		.join(", ") ?? "Yes";
};

const HelpdeskLink: FC<{ email: string }> = ({ email }) => urls.moderation.helpdeskContact(email) && (
	<Link
		className="ml-1 inline-flex align-middle opacity-75 hover:opacity-100"
		href={urls.moderation.helpdeskContact(email)}
		target="_blank"
		title="Search helpdesk"
	>
		<Headset className="size-4" />
	</Link>
);

export const ProfileModeratorInfo: FC<{
	userId: string;
}> = ({ userId }) => {
	const session = useOptionalSession();
	const now = useMountTime();
	const dialogs = useDialog();
	const user = useUser(userId);
	const [systemLanguage] = useLocale();
	const [{ data: genders }, { data: languages }] = useSuspenseQueries({
		queries: [
			queryOptions({ ...gendersOptions({ locale: systemLanguage }), select: byId }),
			queryOptions({ ...languagesOptions({ locale: systemLanguage }), select: byId })
		]
	});

	const languageNames = useMemo(
		() => new Intl.DisplayNames(intlLocale(systemLanguage), { type: "language" }),
		[systemLanguage]
	);

	const [shown, setShown] = usePreferences(
		"profile-moderator-info-visible",
		false
	);

	const ShownIcon = shown ? Eye : EyeOff;

	if (!user || !session || !session.user?.tags?.includes("moderator")) return null;

	const isAdmin = session.user.tags.includes("admin");

	return (
		<div
			data-sensitive
			className="-mx-4 flex flex-col gap-4 rounded-xl bg-white-30 px-4 py-3 font-mono shadow-brand-inset select-children dark:bg-black-90/80 dark:text-white-20 vision:bg-white-30/70"
		>
			<button className="flex items-center gap-2" type="button" onClick={() => setShown(!shown)}>
				<ShownIcon className="mt-0.5 size-4 shrink-0" />
				<span className="text-sm select-none">
					Sensitive Information
				</span>
			</button>
			{shown && (
				<>
					<div className="flex flex-col">
						<span>
							<span className="font-bold">Moderator Note (private):</span>
							{" "}
							<span
								className={twMerge(
									"cursor-pointer hover:underline",
									user.moderator_note && "text-yellow-600"
								)}
								onClick={() => {
									const dialog = <ModeratorNoteDialog user={user} onClose={() => dialogs.remove(dialog)} />;
									dialogs.add(dialog);
								}}
							>
								{stripTimestamps(user.moderator_note)}
							</span>
						</span>
					</div>
					<div className="flex flex-col">
						<span>
							<span className="font-bold">ID:</span>
							{" "}
							<CopyClick value={user.id}>
								<span className="hover:underline">{user.id}</span>
							</CopyClick>
						</span>
						<span>
							<span className="font-bold">Legacy ID:</span>
							{" "}
							<CopyClick value={user.talkjs_id}>
								<span className="hover:underline">{user.talkjs_id}</span>
							</CopyClick>
						</span>
						<span>
							<span className="font-bold">Profile link:</span>
							{" "}
							<CopyClick value={user.profile?.slug}>
								<span className="hover:underline">{user.profile?.slug}</span>
							</CopyClick>
						</span>
						<span>
							<span className="font-bold">Email:</span>
							{" "}
							<CopyClick value={user.email ?? null}>
								<span
									className={twMerge(
										"cursor-pointer hover:underline",
										!user.email_confirmed_at && "text-red-600"
									)}
								>
									{user.email}
								</span>
							</CopyClick>
							{isAdmin && user.email && <HelpdeskLink email={user.email} />}
						</span>
						{user.previous_email && (
							<span>
								<span className="font-bold">Previous email:</span>
								{" "}
								<CopyClick value={user.previous_email}>
									<span className="cursor-pointer hover:underline">
										{user.previous_email}
									</span>
								</CopyClick>
								{isAdmin && <HelpdeskLink email={user.previous_email} />}
							</span>
						)}
						{user.previous_phone_number && (
							<span>
								<span className="font-bold">Previous phone:</span>
								{" "}
								<CopyClick value={user.previous_phone_number}>
									<span className="cursor-pointer hover:underline">
										{user.previous_phone_number}
									</span>
								</CopyClick>
							</span>
						)}
						{authConnectionTypes.map((type) => {
							const connection = user.connections?.find((connection) => connection.type === type);
							if (!connection) return null;

							return (
								<span key={type}>
									<span className="font-bold">
										{ConnectionMetadata[type].name}
										:
									</span>
									{" "}
									<CopyClick value={connection.display_name}>
										<span className="cursor-pointer hover:underline">
											{connection.display_name}
										</span>
									</CopyClick>
								</span>
							);
						})}
					</div>
					<div className="flex flex-col">
						{user.created_at && (
							<span>
								<span className="font-bold">Registered:</span>
								{" "}
								<CopyClick value={user.created_at}>
									<DateTimeRelative
										className="hover:underline"
										value={user.created_at}
									/>
								</CopyClick>
							</span>
						)}
						{user.last_login_at && (
							<span>
								<span className="font-bold">Last login:</span>
								{" "}
								<CopyClick value={user.last_login_at}>
									<DateTimeRelative
										className="hover:underline"
										value={user.last_login_at}
									/>
								</CopyClick>
								{user.last_login_ip && (
									<>
										{" from "}
										<CopyClick value={user.last_login_ip}>
											<span className="hover:underline">{user.last_login_ip}</span>
										</CopyClick>
									</>
								)}
								{user.last_login_method && ` via ${loginMethodLabel(user.last_login_method)}`}
							</span>
						)}
						{user.exact_active_at && (
							<span>
								<span className="font-bold">Last active:</span>
								{" "}
								<CopyClick value={user.exact_active_at}>
									<DateTimeRelative
										className="hover:underline"
										value={user.exact_active_at}
									/>
								</CopyClick>
							</span>
						)}
						<span>
							<span className="font-bold">Platforms:</span>
							{" "}
							<span>
								{user.platforms && user.platforms.length > 0
									? user.platforms
											.map((platform) => platformLabels[platform] ?? platform)
											.join(", ")
									: "None"}
							</span>
						</span>
						<span>
							<span className="font-bold">Regions:</span>
							{" "}
							<span>
								{user.regions?.length
									? user.regions
											.map((location) => {
												const parts = location.split(", ");
												const country = parts.pop()!;

												return [
													...parts,
													/^[A-Z]{2}$/.test(country)
														? getCountryName(systemLanguage, country) ?? country
														: country
												].join(", ");
											})
											.join("; ")
									: "None"}
							</span>
						</span>
						<span>
							<span className="font-bold">Date of birth:</span>
							{" "}
							<span>{user.born_at}</span>
						</span>
						{user.age_verifications
							?.toSorted((a, b) => ageVerificationProviders.indexOf(a.provider) - ageVerificationProviders.indexOf(b.provider))
							.map((verification) => (
								<span key={verification.provider}>
									<span className="font-bold">
										{ageVerificationLabels[verification.provider]}
										:
									</span>
									{" "}
									<span className={adult(verification) ? "text-green-600" : "text-red-600"}>
										{formatAgeRange(verification)}
										{" "}
										{formatAgeVerificationMethod(verification)}
										<CopyClick value={verification.completed_at}>
											<DateTimeRelative
												className="hover:underline"
												value={verification.completed_at}
											/>
										</CopyClick>
									</span>
								</span>
							))}
					</div>
					<div className="flex flex-col">
						<span>
							<span className="font-bold">Status:</span>
							{" "}
							<span
								className={twMerge(
									"inline-flex gap-2",
									user.status === "visible"
										? "text-green-600"
										: user.status === "finished_profile"
											? "text-yellow-600"
											: user.status === "onboarded"
												? "text-orange-600"
												: "text-red-600"
								)}
							>
								{capitalize(user.status).replace("_", " ")}
								{user.status === "visible"
									? (
											<>
												<Eye />
												{user.tns_discord_in_biography && (
													<span className="text-red-600">
														(hidden from non-visible users)
													</span>
												)}
											</>
										)
									: (
											<EyeOff />
										)}
							</span>
						</span>
						<span>
							<span className="font-bold">Banned:</span>
							{" "}
							{user.banned_at
								? (
										<CopyClick value={user.banned_at}>
											<DateTimeRelative
												className="text-red-600 hover:underline"
												value={user.banned_at}
											/>
										</CopyClick>
									)
								: (
										<span>No</span>
									)}
						</span>
						<span>
							<span className="font-bold">Auto shadowbanned:</span>
							{" "}
							{user.auto_shadowbanned_at
								? (
										<CopyClick value={user.auto_shadowbanned_at}>
											<DateTimeRelative
												className="text-red-600 hover:underline"
												value={user.auto_shadowbanned_at}
											/>
										</CopyClick>
									)
								: (
										<span>No</span>
									)}
						</span>
						<span>
							<span className="font-bold">Warn shadowbanned:</span>
							{" "}
							{user.warn_shadowbanned_at
								? (
										<CopyClick value={user.warn_shadowbanned_at}>
											<DateTimeRelative
												className="text-red-600 hover:underline"
												value={user.warn_shadowbanned_at}
											/>
										</CopyClick>
									)
								: (
										<span>No</span>
									)}
						</span>
						<span>
							<span className="font-bold">Indef. shadowbanned:</span>
							{" "}
							{user.indef_shadowbanned_at
								? (
										<CopyClick value={user.indef_shadowbanned_at}>
											<DateTimeRelative
												className="text-red-600 hover:underline"
												value={user.indef_shadowbanned_at}
											/>
										</CopyClick>
									)
								: (
										<span>No</span>
									)}
						</span>
						<span>
							<span className="font-bold">Deactivated:</span>
							{" "}
							{user.deactivated_at
								? (
										<CopyClick value={user.deactivated_at}>
											<DateTimeRelative
												className="text-red-600 hover:underline"
												value={user.deactivated_at}
											/>
										</CopyClick>
									)
								: (
										<span>No</span>
									)}
						</span>
						<span>
							<span className="font-bold">Premium:</span>
							{" "}
							{user.premium
								? (
										<span className="text-green-600">
											{/* Its own boundary, so loading the plans doesn't put the whole profile back to its skeleton. */}
											<Suspense fallback="Yes">
												<PremiumPlans userId={user.id} />
											</Suspense>
										</span>
									)
								: (
										<span>No</span>
									)}
						</span>
						<span>
							<span className="font-bold">Payments banned:</span>
							{" "}
							{user.payments_banned_at
								? (
										<CopyClick value={user.payments_banned_at}>
											<DateTimeRelative
												className="text-red-600"
												value={user.payments_banned_at}
											/>
										</CopyClick>
									)
								: (
										<span>No</span>
									)}
						</span>
						{user.retained_until && (
							<span>
								<span className="font-bold">Retained until:</span>
								{" "}
								<CopyClick value={user.retained_until}>
									<DateTimeRelative className="text-orange-600" value={user.retained_until} />
								</CopyClick>
							</span>
						)}
						{user.deleted_at && (
							<span>
								<span className="font-bold">Deleted:</span>
								{" "}
								<CopyClick value={user.deleted_at}>
									<DateTimeRelative className="text-red-600" value={user.deleted_at} />
								</CopyClick>
							</span>
						)}
						<span>
							<span className="font-bold">Discord in bio:</span>
							{" "}
							{user.tns_discord_in_biography
								? (
										<CopyClick value={user.tns_discord_in_biography}>
											<DateTimeRelative
												className={
													new Date(user.tns_discord_in_biography).getTime() > now
														? "text-orange-600"
														: "text-red-600"
												}
												value={user.tns_discord_in_biography}
											/>
										</CopyClick>
									)
								: (
										<span>No</span>
									)}
						</span>
					</div>
					<span>
						<span className="font-bold">Warning (visible to user):</span>
						{" "}
						<span className={user.moderator_message ? "text-yellow-600" : undefined}>
							{user.moderator_message ?? "None"}
						</span>
					</span>
					{user.match_count != null && user.blocked_by_count != null && (
						<div className="flex flex-col">
							<span>
								<span className="font-bold">Matches:</span>
								{" "}
								<span>{user.match_count}</span>
							</span>
							<span>
								<span className="font-bold">Blocked by:</span>
								{" "}
								<span>{user.blocked_by_count}</span>
							</span>
							<span>
								<span className="font-bold">Ratio:</span>
								{" "}
								<span>
									{user.match_count > 0
										? (user.blocked_by_count / user.match_count).toFixed(3)
										: "N/A"}
								</span>
							</span>
						</div>
					)}
					<span>
						<span className="font-bold">Looking for:</span>
						{" "}
						<span>
							{user.profile.preferences?.agemin ?? 18}
							-
							{user.profile.preferences?.agemax ?? "99+"}
							{" "}
							{user.profile.preferences?.genders
								?.map((id) => genders[id]?.name ?? id)
								.join(", ")}
						</span>
					</span>
					<span>
						<span className="font-bold">Language:</span>
						{" "}
						<span>
							{
								user.preferences?.language
									? (languages[user.preferences.language]?.name
										?? languageNames.of(user.preferences.language)
										?? user.preferences.language)
									: "None"
							}
						</span>
					</span>
					<span>
						<span className="font-bold">Tags:</span>
						{" "}
						<span>
							{user.tags && user.tags.length > 0
								? user.tags?.join(", ")
								: "None"}
						</span>
					</span>
					{isAdmin && (
						<div className="flex flex-col">
							<span>
								<span className="font-bold">RevenueCat customer:</span>
								{" "}
								<InlineLink
									className="underline"
									highlight={false}
									href={urls.moderation.revenuecatCustomer(user.revenuecat_id)}
								>
									{user.revenuecat_id}
								</InlineLink>
							</span>
							<span>
								<span className="font-bold">Chargebee customer:</span>
								{" "}
								<InlineLink
									className="underline"
									highlight={false}
									href={urls.moderation.chargebeeCustomer(user.chargebee_id)}
								>
									{user.chargebee_id}
								</InlineLink>
							</span>
							<span>
								<span className="font-bold">Stripe customer:</span>
								{" "}
								<InlineLink
									className="underline"
									highlight={false}
									href={`https://dashboard.stripe.com/customers/${user.stripe_id}`}
								>
									{user.stripe_id}
								</InlineLink>
							</span>
						</div>
					)}
					<hr className="border-t-2 border-black-50/20 dark:border-white-50/20" />
					<ProfileModerationHistory user={user} />
				</>
			)}
		</div>
	);
};
