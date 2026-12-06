import { Plus } from "lucide-react";

import { createFlag } from "@flirtual/api-client";
import type { Flag } from "@flirtual/api-client";
import { searchFlagsQueryKey } from "@flirtual/api-client/react-query";
import { Form } from "~/components/forms";
import { FormButton } from "~/components/forms/button";
import { InputText } from "~/components/inputs";
import { InputCountrySelect } from "~/components/inputs/specialized";
import { useToast } from "~/hooks/use-toast";
import { invalidate } from "~/query";

export const AddFlagForm: React.FC<{ type: Flag["type"] }> = ({ type }) => {
	const toasts = useToast();

	return (
		<div className="flex flex-col gap-2">
			<span className="text-lg font-semibold">
				{type === "email"
					? "Block a domain"
					: type === "country"
						? "Flag a country"
						: (
								<>
									Add new
									{" "}
									{type}
									{" "}
									flag
								</>
							)}
			</span>
			<Form
				fields={{
					flag: ""
				}}
				className="flex w-full gap-2"
				onSubmit={async (body) => {
					await createFlag({ body: { type, flag: body.flag } });
					toasts.add(type === "email" ? "Blocked domain" : "Added flag");
					invalidate({ queryKey: searchFlagsQueryKey() });
				}}
			>
				{({ FormField }) => (
					<>
						<div className="flex-1">
							<FormField name="flag">
								{(field) => type === "country"
									? (
											<InputCountrySelect
												{...field.props}
												onChange={(value) => field.props.onChange(value ?? "")}
											/>
										)
									: (
											<InputText
												{...field.props}
												placeholder={type === "email" ? "domain.com" : "keyword/phrase"}
											/>
										)}
							</FormField>
						</div>
						<FormButton Icon={Plus} size="sm">
							Add
						</FormButton>
					</>
				)}
			</Form>
		</div>
	);
};
