import type { ReactNode } from "react";

import { cn } from "#/lib/utils";

/** The top of an iPhone, standing on the end of its section. */
export function PhoneTop({ children, className }: { children: ReactNode; className?: string }) {
	return (
		<div
			className={cn(
				"-mb-px w-[min(24.5rem,86%)] rounded-t-[3.75rem] bg-[#0b0a0a] p-3.25 pb-0 ring-[1.5px] ring-[#59361b]",
				className,
			)}
		>
			{children}
		</div>
	);
}
