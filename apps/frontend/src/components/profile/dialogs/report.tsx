import { useSuspenseQuery } from "@tanstack/react-query";
import { useState } from "react";
import type { FC, PropsWithChildren } from "react";
import { useTranslation } from "react-i18next";

import { createReport } from "@flirtual/api-client";
import type { User } from "~/api/user";
import { Button } from "~/components/button";
import {
	Dialog,
	DialogBody,
	DialogContent,
	DialogFooter,
	DialogHeader,
	DialogTitle
} from "~/components/dialog/dialog";
import { Form, FormButton } from "~/components/forms";
import type { ImageSetValue } from "~/components/forms/input-image-set";
import { InputLabel, InputLabelHint, InputSelect, InputTextArea } from "~/components/inputs";
import { UserThumbnail } from "~/components/user-avatar";
import { reportReasonsOptions } from "~/data";
import { invalidateMatch, useQueue } from "~/hooks/use-queue";
import { useOptionalSession } from "~/hooks/use-session";
import { useToast } from "~/hooks/use-toast";
import { useLocale } from "~/i18n";
import { lazy } from "~/lazy";

// Profiles carry this dialog, but few people open it.
const InputImageSet = lazy(() => import("~/components/forms/input-image-set").then(({ InputImageSet }) => InputImageSet));

export const ReportDialog: FC<PropsWithChildren<{ user: User }>> = ({
	user,
	children
}) => {
	const session = useOptionalSession();
	const { t } = useTranslation();
	const [locale] = useLocale();

	const toasts = useToast();

	const { removeAll: removeFromQueue } = useQueue();

	const { data: reasons } = useSuspenseQuery(reportReasonsOptions({ locale }));
	const defaultReason = reasons[0]!;

	const [open, setOpen] = useState(false);

	const detailsRequiredReasons = new Set([
		"harassment",
		"impersonation",
		"scam",
		"underage",
		"illegal_content",
		"other"
	]);

	return (
		<Dialog open={open} onOpenChange={setOpen}>
			{children}
			<DialogContent>
				<DialogHeader>
					<DialogTitle>{t("report_profile")}</DialogTitle>
				</DialogHeader>
				<DialogBody>
					<Form
						fields={{
							targetId: user.id,
							reasonId:
								typeof defaultReason === "object"
									? defaultReason.id
									: defaultReason,
							message: "",
							images: [] as Array<ImageSetValue>
						}}
						className="flex flex-col gap-8"
						requireChange={false}
						onSubmit={async ({ reasonId, targetId, message, ...values }) => {
							if (!reasonId) return;

							await createReport({
								body: {
									reason_id: reasonId,
									target_id: targetId,
									message,
									images: values.images.map((image) => image.id).filter(Boolean)
								}
							});

							await Promise.all([
								invalidateMatch(user.id),
								removeFromQueue(user.id)
							]);

							window.scrollTo({ top: 0, behavior: "smooth" });

							toasts.add(t("report_submitted"));
							setOpen(false);
						}}
					>
						{({ FormField, fields }) => {
							const detailsRequired = detailsRequiredReasons.has(fields.reasonId.props.value as string);

							return (
								<>
									<FormField name="targetId">
										{() => (
											<div className="flex items-center gap-4">
												<UserThumbnail data-sensitive user={user} />
												<div className="flex flex-col">
													<span data-sensitive className="text-lg leading-none font-semibold">
														{user.profile.display_name || t("unnamed_user")}
													</span>
													{session?.user.tags?.includes("moderator") && (
														<span data-sensitive className="font-mono text-sm brightness-75">
															{user.id}
														</span>
													)}
												</div>
											</div>
										)}
									</FormField>
									<FormField name="reasonId">
										{(field) => (
											<InputSelect
												{...field.props}
												options={reasons.map(({ id, name }) => {
													return {
														id,
														name: name || id
													};
												})}
											/>
										)}
									</FormField>
									<FormField name="message">
										{(field) => (
											<>
												<InputLabel {...field.labelProps}>
													{t("details")}
												</InputLabel>
												<InputTextArea
													{...field.props}
													placeholder={detailsRequired ? t("report_details_required_placeholder") : t("report_details_optional_placeholder")}
													required={detailsRequired}
													rows={6}
												/>
											</>
										)}
									</FormField>
									<FormField name="images">
										{(field) => (
											<>
												<InputLabel
													{...field.labelProps}
													inline
													hint={(
														<InputLabelHint className="vision:text-black-50">
															{t("report_evidence_label")}
														</InputLabelHint>
													)}

												>
													{t("attachments")}
												</InputLabel>
												<InputImageSet type="report" {...field.props} />
											</>
										)}
									</FormField>
									<DialogFooter>
										<Button
											kind="tertiary"
											size="sm"
											onClick={() => setOpen(false)}
										>
											{t("cancel")}
										</Button>
										<FormButton size="sm">{t("report")}</FormButton>
									</DialogFooter>
								</>
							);
						}}
					</Form>
				</DialogBody>
			</DialogContent>
		</Dialog>
	);
};
