// The app's own useQuery suspends, which would hold the whole shell behind a
// platform round-trip. Read the range without blocking and act once it lands.
import { useQuery } from "@tanstack/react-query";
import type { PropsWithChildren } from "react";
import { useEffect, useState } from "react";
import { useTranslation } from "react-i18next";

import { recordAgeRange } from "@flirtual/api-client";
import type { AgeRange } from "~/age-range";
import { useDevice } from "~/hooks/use-device";
import { useOptionalSession } from "~/hooks/use-session";
import { getPreferences, setPreferences } from "~/preferences";
import { ageRangeFetcher, ageRangeKey, queryClient, sessionFetcher, sessionKey } from "~/query";
import { urls } from "~/urls";

import { Button, ButtonLink } from "./button";
import { ModelCard } from "./model-card";

const unknownRange: AgeRange = { group: "unknown" };

const reportedKey = "age_range_reported";

function useReportAgeRange({ group, platform, declaration, ageLower, ageUpper }: AgeRange) {
	const session = useOptionalSession();
	const userId = session?.user.id;

	const resolved = group !== "unknown" && group !== "unresolved";

	useEffect(() => {
		if (!resolved || !userId || platform === "web" || !platform) return;

		const reported = JSON.stringify([userId, platform, declaration, ageLower, ageUpper]);

		void getPreferences<string>(reportedKey)
			.catch(() => null)
			.then(async (previous) => {
				if (previous === reported) return;

				await recordAgeRange({
					path: { user_id: userId },
					body: { provider: platform, declaration, age_lower: ageLower, age_upper: ageUpper }
				});
				await setPreferences(reportedKey, reported).catch(() => {});

				// A range under 18 bans the account. A child sees the block gate; anyone
				// else can verify their age.
				const session = await queryClient.fetchQuery({ queryKey: sessionKey(), queryFn: sessionFetcher, staleTime: 0 });
				if (session?.user.ban && group !== "child") window.location.href = urls.verifyAge;
			})
			.catch((reason) => console.error(reason));
	}, [resolved, group, userId, platform, declaration, ageLower, ageUpper]);
}

function AgeCard({ children, title }: PropsWithChildren<{ title: string }>) {
	return (
		<div className="flex min-h-screen w-full grow flex-col items-center overflow-x-clip desktop:flex-col desktop:p-8">
			<ModelCard branded miniFooter title={title}>
				{children}
			</ModelCard>
		</div>
	);
}

function AgeBlocked() {
	const { t } = useTranslation();

	return (
		<AgeCard title={t("age_blocked_title")}>
			<p>{t("age_blocked_description")}</p>
		</AgeCard>
	);
}

// The platform reports an age obligation but the user has not shared their age.
// We must direct them to resolve in Google Play or share in Apple Settings.
function AgeUnresolved() {
	const { t } = useTranslation();
	const { apple } = useDevice();
	const [pending, setPending] = useState(false);

	return (
		<AgeCard title={t("age_unresolved_title")}>
			<div className="flex flex-col gap-6">
				<p>{t(apple ? "age_unresolved_apple" : "age_unresolved_google")}</p>
				<div className="flex flex-col gap-4">
					{/* Apple Settings isn't linkable. */}
					{!apple && (
						<ButtonLink href="https://play.google.com/store" kind="secondary">
							{t("open_google_play")}
						</ButtonLink>
					)}
					<Button
						pending={pending}
						onClick={async () => {
							setPending(true);
							await queryClient.refetchQueries({ queryKey: ageRangeKey() });
							setPending(false);
						}}
					>
						{t("try_again")}
					</Button>
				</div>
			</div>
		</AgeCard>
	);
}

export function AgeGate({ children }: PropsWithChildren) {
	const { data: range = unknownRange } = useQuery({
		queryKey: ageRangeKey(),
		queryFn: ageRangeFetcher,
		staleTime: Number.POSITIVE_INFINITY
	}, queryClient);

	useReportAgeRange(range);

	if (range.group === "child") return <AgeBlocked />;
	if (range.group === "unresolved") return <AgeUnresolved />;

	return children;
}
