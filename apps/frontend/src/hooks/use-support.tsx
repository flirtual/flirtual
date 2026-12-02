import { useCallback } from "react";

import type { SupportOptions } from "~/components/support/dialog";
import { SupportDialog } from "~/components/support/dialog";

import { useConfig } from "./use-config";
import { useDialog } from "./use-dialog";

export function useSupport({ title, confirmation, knowledgeBase, group }: SupportOptions = {}) {
	const { support, knowledgeBase: knowledgeBaseLoaded } = useConfig();
	const { add, remove } = useDialog();

	const openSupport = useCallback(() => {
		const dialog = (
			<SupportDialog
				confirmation={confirmation}
				group={group}
				knowledgeBase={knowledgeBase !== false && knowledgeBaseLoaded}
				title={title}
				onClose={() => remove(dialog)}
			/>
		);

		add(dialog);
	}, [add, remove, confirmation, group, knowledgeBase, knowledgeBaseLoaded, title]);

	return { available: support, openSupport };
}
