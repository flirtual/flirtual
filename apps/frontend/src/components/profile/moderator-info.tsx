import { queryOptions, useSuspenseQueries } from "@tanstack/react-query";
import { Eye, EyeOff, Headset } from "lucide-react";
import { useMemo } from "react";
import type { FC } from "react";
import { capitalize } from "remeda";
import { twMerge } from "tailwind-merge";

import type { AgeVerificationProvider } from "~/api/age-verification";
import { ConnectionMetadata } from "~/api/connections";
import type { ConnectionType } from "~/api/connections";
import { byId, gendersOptions, languagesOptions } from "~/api/data";
import type { EntitlementStore } from "~/api/subscription";
import type { UserAgeVerification } from "~/api/user";
import { activeEntitlements, premium } from "~/api/user";
import { useDialog } from "~/hooks/use-dialog";
import { useMountTime } from "~/hooks/use-mount-time";
import { usePreferences } from "~/hooks/use-preferences";
import { useOptionalSession } from "~/hooks/use-session";
import { useUser } from "~/hooks/use-user";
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

function stripTimestamps(note: string | undefined): string {
	if (!note) return "None";

	const lines = note.split("\n");
	const filteredLines = lines.filter((line) =>
		!/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} /.test(line.trim())
	);

	return filteredLines.join("\n").trim() || "None";
}

const ageVerificationProviders: Array<AgeVerificationProvider> = ["yoti", "android", "apple"];

const ageVerificationLabels: Record<AgeVerificationProvider, string> = {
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

const storeLabels: Record<EntitlementStore, string> = {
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
	transfer: "Session transfer"
};

function loginMethodLabel(method: string): string {
	return loginMethodLabels[method]
		?? ConnectionMetadata[method as ConnectionType]?.name
		?? method;
}

function adult({ ageLower, ageUpper }: UserAgeVerification): boolean {
	if (ageUpper != null && ageUpper < 18) return false;
	return (ageLower ?? 18) >= 18;
}

function formatAgeRange({ ageLower, ageUpper }: UserAgeVerification): string {
	if (ageLower != null && ageUpper != null)
		return ageLower === ageUpper ? String(ageLower) : `${ageLower}-${ageUpper}`;
	if (ageLower != null) return `${ageLower}+`;
	if (ageUpper != null) return `under ${ageUpper + 1}`;
	return "18+";
}

function formatAgeVerificationMethod({ method, declaration }: UserAgeVerification): string | null {
	const value = method ?? declaration;
	return value ? `${value} ` : null;
}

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
			data-block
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
									user.moderatorNote && "text-yellow-600"
								)}
								onClick={() => {
									const dialog = <ModeratorNoteDialog user={user} onClose={() => dialogs.remove(dialog)} />;
									dialogs.add(dialog);
								}}
							>
								{stripTimestamps(user.moderatorNote)}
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
							<CopyClick value={user.talkjsId}>
								<span className="hover:underline">{user.talkjsId}</span>
							</CopyClick>
						</span>
						<span>
							<span className="font-bold">Profile link:</span>
							{" "}
							<CopyClick value={user.slug}>
								<span className="hover:underline">{user.slug}</span>
							</CopyClick>
						</span>
						<span>
							<span className="font-bold">Email:</span>
							{" "}
							<CopyClick value={user.email ?? null}>
								<span
									className={twMerge(
										"cursor-pointer hover:underline",
										!user.emailConfirmedAt && "text-red-600"
									)}
								>
									{user.email}
								</span>
							</CopyClick>
							{isAdmin && user.email && <HelpdeskLink email={user.email} />}
						</span>
						{user.previousEmail && (
							<span>
								<span className="font-bold">Previous email:</span>
								{" "}
								<CopyClick value={user.previousEmail}>
									<span className="cursor-pointer hover:underline">
										{user.previousEmail}
									</span>
								</CopyClick>
								{isAdmin && <HelpdeskLink email={user.previousEmail} />}
							</span>
						)}
						{user.previousPhoneNumber && (
							<span>
								<span className="font-bold">Previous phone:</span>
								{" "}
								<CopyClick value={user.previousPhoneNumber}>
									<span className="cursor-pointer hover:underline">
										{user.previousPhoneNumber}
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
									<CopyClick value={connection.displayName}>
										<span className="cursor-pointer hover:underline">
											{connection.displayName}
										</span>
									</CopyClick>
								</span>
							);
						})}
					</div>
					<div className="flex flex-col">
						{user.createdAt && (
							<span>
								<span className="font-bold">Registered:</span>
								{" "}
								<CopyClick value={user.createdAt}>
									<DateTimeRelative
										className="hover:underline"
										value={user.createdAt}
									/>
								</CopyClick>
							</span>
						)}
						{user.activeAt && (
							<span>
								<span className="font-bold">Last login:</span>
								{" "}
								<CopyClick value={user.activeAt}>
									<DateTimeRelative
										className="hover:underline"
										value={user.activeAt}
									/>
								</CopyClick>
								{user.lastLoginMethod && ` (${loginMethodLabel(user.lastLoginMethod)})`}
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
							<span className="font-bold">Login locations:</span>
							{" "}
							<span>
								{user.loginLocations && user.loginLocations.length > 0
									? user.loginLocations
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
							<span>{user.bornAt}</span>
						</span>
						{user.ageVerifications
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
										<CopyClick value={verification.completedAt}>
											<DateTimeRelative
												className="hover:underline"
												value={verification.completedAt}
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
												{user.tnsDiscordInBiography && (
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
							{user.bannedAt
								? (
										<CopyClick value={user.bannedAt}>
											<DateTimeRelative
												className="text-red-600 hover:underline"
												value={user.bannedAt}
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
							{user.autoShadowbannedAt
								? (
										<CopyClick value={user.autoShadowbannedAt}>
											<DateTimeRelative
												className="text-red-600 hover:underline"
												value={user.autoShadowbannedAt}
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
							{user.warnShadowbannedAt
								? (
										<CopyClick value={user.warnShadowbannedAt}>
											<DateTimeRelative
												className="text-red-600 hover:underline"
												value={user.warnShadowbannedAt}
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
							{user.indefShadowbannedAt
								? (
										<CopyClick value={user.indefShadowbannedAt}>
											<DateTimeRelative
												className="text-red-600 hover:underline"
												value={user.indefShadowbannedAt}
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
							{user.deactivatedAt
								? (
										<CopyClick value={user.deactivatedAt}>
											<DateTimeRelative
												className="text-red-600 hover:underline"
												value={user.deactivatedAt}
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
							{premium(user)
								? (
										<span className="text-green-600">
											{activeEntitlements(user)
												.map((entitlement) => `${entitlement.plan.name} (${storeLabels[entitlement.store]})`)
												.join(", ")}
										</span>
									)
								: (
										<span>No</span>
									)}
						</span>
						<span>
							<span className="font-bold">Payments banned:</span>
							{" "}
							{user.paymentsBannedAt
								? (
										<CopyClick value={user.paymentsBannedAt}>
											<DateTimeRelative
												className="text-red-600"
												value={user.paymentsBannedAt}
											/>
										</CopyClick>
									)
								: (
										<span>No</span>
									)}
						</span>
						{user.retainedUntil && (
							<span>
								<span className="font-bold">Retained until:</span>
								{" "}
								<CopyClick value={user.retainedUntil}>
									<DateTimeRelative className="text-orange-600" value={user.retainedUntil} />
								</CopyClick>
							</span>
						)}
						{user.deletedAt && (
							<span>
								<span className="font-bold">Deleted:</span>
								{" "}
								<CopyClick value={user.deletedAt}>
									<DateTimeRelative className="text-red-600" value={user.deletedAt} />
								</CopyClick>
							</span>
						)}
						<span>
							<span className="font-bold">Discord in bio:</span>
							{" "}
							{user.tnsDiscordInBiography
								? (
										<CopyClick value={user.tnsDiscordInBiography}>
											<DateTimeRelative
												className={
													new Date(user.tnsDiscordInBiography).getTime() > now
														? "text-orange-600"
														: "text-red-600"
												}
												value={user.tnsDiscordInBiography}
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
						<span className={user.moderatorMessage && "text-yellow-600"}>
							{user.moderatorMessage ?? "None"}
						</span>
					</span>
					{user.matchCount != null && user.blockedByCount != null && (
						<div className="flex flex-col">
							<span>
								<span className="font-bold">Matches:</span>
								{" "}
								<span>{user.matchCount}</span>
							</span>
							<span>
								<span className="font-bold">Blocked by:</span>
								{" "}
								<span>{user.blockedByCount}</span>
							</span>
							<span>
								<span className="font-bold">Ratio:</span>
								{" "}
								<span>
									{user.matchCount > 0
										? (user.blockedByCount / user.matchCount).toFixed(3)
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
									href={urls.moderation.revenuecatCustomer(user.revenuecatId)}
								>
									{user.revenuecatId}
								</InlineLink>
							</span>
							<span>
								<span className="font-bold">Chargebee customer:</span>
								{" "}
								<InlineLink
									className="underline"
									highlight={false}
									href={urls.moderation.chargebeeCustomer(user.chargebeeId)}
								>
									{user.chargebeeId}
								</InlineLink>
							</span>
							<span>
								<span className="font-bold">Stripe customer:</span>
								{" "}
								<InlineLink
									className="underline"
									highlight={false}
									href={`https://dashboard.stripe.com/customers/${user.stripeId}`}
								>
									{user.stripeId}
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
