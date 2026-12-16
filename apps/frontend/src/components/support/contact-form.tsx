import { Paperclip, X } from "lucide-react";
import type { FC } from "react";
import { useRef } from "react";
import { useTranslation } from "react-i18next";

import { createSupportTicket } from "@flirtual/api-client";
import type { CreateSupportTicketData } from "@flirtual/api-client";
import { Form, FormButton } from "~/components/forms";
import { InputLabel, InputLabelHint, InputText, InputTextArea } from "~/components/inputs";
import { useOptionalSession } from "~/hooks/use-session";

export type SupportGroup = NonNullable<CreateSupportTicketData["body"]["group"]>;

// What the API takes: five files, 15 MB in all.
const maxSupportAttachments = 5;
const maxSupportAttachmentsSize = 15_000_000;

const AttachmentsInput: FC<{
	id: string;
	value: Array<File>;
	disabled: boolean;
	onChange: (value: Array<File>) => void;
}> = ({ id, value, disabled, onChange }) => {
	const { t } = useTranslation();
	const inputReference = useRef<HTMLInputElement>(null);

	return (
		<div className="flex flex-col gap-2">
			{value.length > 0 && (
				<ul className="flex flex-col gap-1">
					{value.map((file, index) => (
						<li
							key={`${file.name}-${file.lastModified}-${file.size}`}
							className="flex items-center gap-2 rounded-xl bg-white-40 px-4 py-2 text-sm shadow-brand-1 dark:bg-black-60"
						>
							<Paperclip className="size-4 shrink-0 opacity-75" />
							<span className="min-w-0 flex-1 truncate">{file.name}</span>
							<button
								className="shrink-0 opacity-75 hover:opacity-100"
								disabled={disabled}
								type="button"
								onClick={() => onChange(value.filter((_, other) => other !== index))}
							>
								<X className="size-4" />
								<span className="sr-only">{t("remove")}</span>
							</button>
						</li>
					))}
				</ul>
			)}
			{value.length < maxSupportAttachments && (
				<button
					className="flex items-center justify-center gap-2 rounded-xl border-2 border-dashed border-black-90/20 px-4 py-3 text-black-60 hover:border-theme-2 hover:text-theme-2 dark:border-white-10/20 dark:text-white-40"
					disabled={disabled}
					type="button"
					onClick={() => inputReference.current?.click()}
				>
					<Paperclip className="size-4" />
					{t("support_add_attachments", { count: maxSupportAttachments })}
				</button>
			)}
			<input
				id={id}
				hidden
				multiple
				accept="image/*,video/*,application/pdf,text/plain"
				ref={inputReference}
				type="file"
				onChange={({ currentTarget }) => {
					const files = [...currentTarget.files ?? []];
					currentTarget.value = "";
					onChange([...value, ...files].slice(0, maxSupportAttachments));
				}}
			/>
		</div>
	);
};

export interface SupportContactFormProps {
	subject?: string;
	group?: SupportGroup;
	onSent: (email: string) => void;
}

export const SupportContactForm: FC<SupportContactFormProps> = ({ subject = "", group, onSent }) => {
	const { t } = useTranslation();
	const session = useOptionalSession();
	const user = session?.user;

	const name = user ? user.profile.display_name || user.profile.slug || "" : "";
	const email = user?.email ?? "";

	return (
		<Form
			fields={{
				name,
				email,
				subject,
				description: "",
				attachments: [] as Array<File>
			}}
			className="flex flex-col gap-6"
			renderCaptcha={false}
			requireChange={false}
			withCaptcha={!user}
			onSubmit={async (values, { captcha, setFieldErrors }) => {
				const size = values.attachments.reduce((total, file) => total + file.size, 0);
				if (size > maxSupportAttachmentsSize) {
					setFieldErrors({
						attachments: [t("errors.must_be_less_than_or_equal_to_{number}", { number: `${maxSupportAttachmentsSize / 1_000_000} MB` })]
					});
					return;
				}

				await createSupportTicket({ body: { ...values, group, captcha: captcha || undefined } });
				onSent(values.email);
			}}
		>
			{({ FormField, captchaWidget }) => (
				<>
					{!name && (
						<FormField name="name">
							{({ props, labelProps }) => (
								<>
									<InputLabel {...labelProps}>{t("support_name")}</InputLabel>
									<InputText {...props} required autoComplete="name" maxLength={100} />
								</>
							)}
						</FormField>
					)}
					{!email && (
						<FormField name="email">
							{({ props, labelProps }) => (
								<>
									<InputLabel {...labelProps}>{t("email_address")}</InputLabel>
									<InputText {...props} required autoComplete="email" type="email" />
								</>
							)}
						</FormField>
					)}
					<FormField name="subject">
						{({ props, labelProps }) => (
							<>
								<InputLabel {...labelProps}>{t("support_subject")}</InputLabel>
								<InputText {...props} required maxLength={255} />
							</>
						)}
					</FormField>
					<FormField name="description">
						{({ props, labelProps }) => (
							<>
								<InputLabel {...labelProps}>{t("support_message")}</InputLabel>
								<InputTextArea {...props} required maxLength={10_000} rows={6} />
							</>
						)}
					</FormField>
					<FormField name="attachments">
						{({ props, labelProps }) => (
							<>
								<InputLabel
									{...labelProps}
									inline
									hint={<InputLabelHint>{t("support_attachments_hint")}</InputLabelHint>}
								>
									{t("attachments")}
								</InputLabel>
								<AttachmentsInput {...props} />
							</>
						)}
					</FormField>
					{captchaWidget}
					<FormButton className="w-full" size="sm">
						{t("send_message")}
					</FormButton>
				</>
			)}
		</Form>
	);
};
