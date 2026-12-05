import { useSuspenseQuery } from "@tanstack/react-query";
import { Loader2, Trash2 } from "lucide-react";
import { useState } from "react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { twMerge } from "tailwind-merge";

import { gendersOptions } from "~/api/data";
import { activeEntitlements } from "~/api/user";
import { CustomWeightSteps, ProfileMonopolyList, ProfileRelationshipList } from "~/api/user/profile";
import { PremiumBadge } from "~/components/badge";
import { Button } from "~/components/button";
import {
	AlertDialog,
	AlertDialogAction,
	AlertDialogCancel,
	AlertDialogContent,
	AlertDialogDescription,
	AlertDialogHeader,
	AlertDialogTitle,
	AlertDialogTrigger
} from "~/components/dialog/alert";
import { DialogFooter } from "~/components/dialog/dialog";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import { InputLabel, InputLabelHint, InputSelect } from "~/components/inputs";
import { InputCheckboxList } from "~/components/inputs/checkbox-list";
import { Slider } from "~/components/inputs/slider";
import { advancedFilters, customInterests, personality, vrTags } from "~/features";
import { resetPasses } from "~/generated/api";
import {
	updateProfileAdvancedFiltersMutation,
	updateProfileCustomWeightsMutation,
	updateProfileMutation,
	updateProfilePreferencesMutation
} from "~/generated/api/@tanstack/react-query.gen";
import type { CustomWeights } from "~/generated/api/types.gen";
import { useOwnProfile, useProfileMutation } from "~/hooks/use-profile";
import { useSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useLocale } from "~/i18n";
import { invalidate } from "~/query";

import { AdvancedFilterSelect } from "./advanced-filter-select";
import {
	advancedFiltersToSelections,
	maximumAdvancedFilters,
	ownFilterKeys,
	selectionsToAdvancedFilters,
	useAdvancedFilterGroups,
	withOwnTagsFirst
} from "./advanced-filters";

const absMinAge = 18;
const absMaxAge = 60;

const useFilterGroups = advancedFilters ? useAdvancedFilterGroups : () => [];

// In the order the form lists them.
const customWeightKeys = [
	"location",
	"monopoly",
	"games",
	"default_interests",
	"custom_interests",
	"personality",
	"relationship_types",
	"languages",
	"domsub",
	"kinks",
	"likes"
] as const satisfies Array<keyof CustomWeights>;

// What matchmaking uses before someone sets their own.
const defaultCustomWeights: CustomWeights = {
	location: 1,
	monopoly: 1,
	games: 1,
	default_interests: 1,
	custom_interests: 1,
	personality: 1,
	relationship_types: 1,
	languages: 1,
	domsub: 1,
	kinks: 1,
	likes: 1
};

export const MatchmakingForm: FC = () => {
	const session = useSession();
	const toasts = useToast();
	const { t } = useTranslation();
	const [locale] = useLocale();

	const genders = useSuspenseQuery(gendersOptions({ locale })).data.filter(
		(gender) => gender.simple || gender.default
	);

	const [passesPending, setPassesPending] = useState(false);

	const { user } = session;
	const profile = useOwnProfile(user.id);
	const { preferences } = profile;
	const customWeights = profile.custom_weights ?? defaultCustomWeights;

	const updateProfile = useProfileMutation(user.id, updateProfileMutation());
	const updatePreferences = useProfileMutation(user.id, updateProfilePreferencesMutation());
	const updateCustomWeights = useProfileMutation(user.id, updateProfileCustomWeightsMutation());
	const updateAdvancedFilters = useProfileMutation(user.id, updateProfileAdvancedFiltersMutation());

	const premium = activeEntitlements(user).length > 0;

	const advancedFilterGroups = useFilterGroups({
		nsfw: !!user.preferences?.nsfw
	});

	// "I only want to see..." shows the user's own tags first; "I don't want
	// to see..." keeps the plain order.
	const includeFilterGroups = withOwnTagsFirst(advancedFilterGroups, ownFilterKeys(profile));

	const advancedFilterSelections = advancedFiltersToSelections(profile.advanced_filters);

	return (
		<Form
			fields={{
				advancedIncludes: advancedFilterSelections.include,
				advancedExcludes: advancedFilterSelections.exclude,
				genders: preferences?.genders || [],
				age: [
					preferences?.agemin ?? absMinAge,
					preferences?.agemax ?? absMaxAge
				],
				relationship_types: profile.relationship_types,
				monopoly: profile.monopoly,
				weight_location: customWeights.location,
				weight_custom_interests: customWeights.custom_interests,
				weight_default_interests: customWeights.default_interests,
				weight_domsub: customWeights.domsub,
				weight_games: customWeights.games,
				weight_kinks: customWeights.kinks,
				weight_likes: customWeights.likes,
				weight_relationship_types: customWeights.relationship_types,
				weight_monopoly: customWeights.monopoly,
				weight_languages: customWeights.languages,
				weight_personality: customWeights.personality
			}}
			className="flex flex-col gap-8"
			onSubmit={async (values) => {
				const [agemin, agemax] = values.age;
				await Promise.all([
					updateProfile.mutateAsync({
						path: { user_id: user.id },
						body: {
							required: ["relationship_types"],
							relationship_types: values.relationship_types,
							monopoly: values.monopoly ?? null
						}
					}),
					updatePreferences.mutateAsync({
						path: { profile_id: user.id },
						body: {
							required: ["genders"],
							agemin: agemin === absMinAge ? null : agemin,
							agemax: agemax === absMaxAge ? null : agemax,
							genders: values.genders
						}
					}),
					updateCustomWeights.mutateAsync({
						path: { user_id: user.id },
						body: {
							custom_weights: {
								location: values.weight_location,
								custom_interests: values.weight_custom_interests,
								default_interests: values.weight_default_interests,
								domsub: values.weight_domsub,
								games: values.weight_games,
								kinks: values.weight_kinks,
								likes: values.weight_likes,
								relationship_types: values.weight_relationship_types,
								monopoly: values.weight_monopoly,
								languages: values.weight_languages,
								personality: values.weight_personality
							}
						}
					}),
					advancedFilters && updateAdvancedFilters.mutateAsync({
						path: { user_id: user.id },
						body: {
							advanced_filters: selectionsToAdvancedFilters(values.advancedIncludes, values.advancedExcludes)
						}
					})
				]);

				toasts.add(t("saved_matchmaking"));
			}}
		>
			{({ FormField, fields }) => (
				<>
					<FormField name="genders">
						{(field) => (
							<>
								<InputLabel {...field.labelProps}>{t("want_to_meet")}</InputLabel>
								<InputCheckboxList
									{...field.props}
									items={genders.map((gender) => {
										const { name, plural } = gender;

										return {
											key: gender.id,
											label: gender.default
												? t("other_genders")
												: (plural ?? name)
										};
									})}
								/>
							</>
						)}
					</FormField>
					<FormField name="age">
						{({ labelProps, props: { value, onChange, ...props } }) => {
							const [min, max] = value as [number, number];

							return (
								<>
									<InputLabel
										{...labelProps}
										hint={
											min === absMinAge && max === absMaxAge
												? t("number_range_plus", { from: min, to: max })
												: max === absMaxAge
													? t("number_plus", { number: min })
													: min === max
														? min
														: t("number_range", { from: min, to: max })
										}
									>
										{t("age_range")}
									</InputLabel>
									<Slider
										{...props}
										max={absMaxAge}
										min={absMinAge}
										value={value}
										onValueChange={onChange}
									/>
								</>
							);
						}}
					</FormField>
					<FormField name="relationship_types">
						{(field) => (
							<>
								<InputLabel className="items-center">{t("im_open_to")}</InputLabel>
								<InputCheckboxList
									{...field.props}
									items={ProfileRelationshipList.map((item) => ({
										key: item,
										label: t(({
											serious: "serious_dating_hint",
											vr: "casual_dating_hint",
											hookups: "hookups_hint",
											friends: "new_friends"
										} as const)[item])
									}))}
								/>
							</>
						)}
					</FormField>
					<FormField name="monopoly">
						{(field) => (
							<>
								<InputLabel>{t("relationship_type")}</InputLabel>
								<InputSelect
									{...field.props}
									optional
									options={ProfileMonopolyList.map((value) => ({
										id: value,
										name: t(value)
									}))}
								/>
							</>
						)}
					</FormField>
					<AlertDialog>
						<AlertDialogTrigger asChild>
							<Button
								className="w-full"
								Icon={passesPending ? Loader2 : Trash2}
								iconClassName={twMerge("h-5", passesPending && "animate-spin")}
								size="sm"
							>
								{t("reset_passes")}
							</Button>
						</AlertDialogTrigger>
						<AlertDialogContent>
							<AlertDialogHeader>
								<AlertDialogTitle>{t("are_you_sure")}</AlertDialogTitle>
							</AlertDialogHeader>
							<AlertDialogDescription>
								{t("reset_passes_description")}
							</AlertDialogDescription>
							<DialogFooter>
								<AlertDialogCancel asChild>
									<Button kind="tertiary" size="sm">
										{t("cancel")}
									</Button>
								</AlertDialogCancel>
								<AlertDialogAction asChild>
									<Button
										size="sm"
										onClick={async () => {
											setPassesPending(true);
											await resetPasses({ throwOnError: true })
												.then(async () => {
													setPassesPending(false);
													toasts.add(t("passes_reset"));

													return invalidate({ predicate: ({ queryKey }) => queryKey[0] === "query" });
												})
												.catch(toasts.addError);
										}}
									>
										{t("reset_passes")}
									</Button>
								</AlertDialogAction>
							</DialogFooter>
						</AlertDialogContent>
					</AlertDialog>
					{advancedFilters && (
						<div className="flex flex-col gap-4">
							<InputLabel className="flex items-center gap-2 text-2xl font-semibold">
								<span>{t("advanced_filters")}</span>
								<PremiumBadge />
							</InputLabel>
							<span>{t("advanced_filters_description")}</span>
							<span>{t("advanced_filters_warning")}</span>
							<FormField name="advancedIncludes">
								{(field) => (
									<>
										<InputLabel {...field.labelProps}>
											{t("advanced_filters_include")}
										</InputLabel>
										<InputLabelHint className="-mt-2">
											{t("advanced_filters_include_hint")}
										</InputLabelHint>
										<AdvancedFilterSelect
											{...field.props}
											groups={includeFilterGroups}
											limit={maximumAdvancedFilters}
											placeholder={t("advanced_filters_placeholder")}
											premium={premium}
										/>
									</>
								)}
							</FormField>
							<FormField name="advancedExcludes">
								{(field) => (
									<>
										<InputLabel {...field.labelProps}>
											{t("advanced_filters_exclude")}
										</InputLabel>
										<InputLabelHint className="-mt-2">
											{t("advanced_filters_exclude_hint")}
										</InputLabelHint>
										<AdvancedFilterSelect
											{...field.props}
											groups={advancedFilterGroups}
											limit={maximumAdvancedFilters}
											placeholder={t("advanced_filters_placeholder")}
											premium={premium}
										/>
									</>
								)}
							</FormField>
						</div>
					)}
					<div className="flex flex-col gap-4">
						<InputLabel className="flex items-center gap-2 text-2xl font-semibold">
							<span>{t("matchmaking_priorities")}</span>
							<PremiumBadge />
						</InputLabel>
						<span>
							{t("matchmaking_priorities_description")}
						</span>
						<span>
							{t("matchmaking_priorities_example")}
						</span>
					</div>
					{customWeightKeys.map((key) => {
						if (
							(key === "monopoly" && !fields.monopoly.props.value)
							|| (key === "relationship_types" && !fields.relationship_types.props.value)
							|| (["domsub", "kinks"].includes(key) && !user.preferences?.nsfw)
							|| (key === "personality" && !personality)
							|| (key === "games" && !vrTags)
							|| (key === "custom_interests" && !customInterests)
						)
							return null;

						return (
							<FormField key={key} name={`weight_${key}`}>
								{({ labelProps, props: { value, onChange, ...props } }) => (
									<>
										<InputLabel
											{...labelProps}
											hint={(
												<InputLabelHint
													className={twMerge(
														"ml-auto",
														value === 0 ? "text-red-500!" : ""
													)}
												>
													{t("number_multiplier", { number: value })}
												</InputLabelHint>
											)}
										>
											<span>
												{
													{
														location: t("location"),
														games: t("shared_vr_games"),
														default_interests: t("shared_interests"),
														custom_interests: t("shared_custom_interests"),
														personality: t("personality_match"),
														relationship_types: t("relationship_types"),
														monopoly:
															fields.monopoly.props.value === "monogamous"
																? t("monogamous")
																: t("nonmonogamous"),
														languages: t("shared_languages"),
														domsub:
															profile.domsub === "dominant"
																? t("submissive")
																: profile.domsub === "submissive"
																	? t("dominant")
																	: profile.domsub === "switch"
																		? t("switch")
																		: t("domsubswitch_match"),
														kinks: t("kink_compatibility"),
														likes: t("people_who_have_liked_you")
													}[key]
												}
											</span>
										</InputLabel>
										<Slider
											{...props}
											disabled={
												key === "location" ? false : !premium
											}
											steps={CustomWeightSteps}
											value={[value]}
											onValueChange={(values) => onChange(values[0]!)}
										/>
									</>
								)}
							</FormField>
						);
					})}
					<FormButton>{t("update")}</FormButton>
				</>
			)}
		</Form>
	);
};
