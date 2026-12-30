import type { ReactNode } from "react";

/** Questions that open one at a time. */
export function Questions({
	items,
	isFirstOpen = false,
}: {
	items: readonly (readonly [question: string, answer: ReactNode])[];
	isFirstOpen?: boolean;
}) {
	return (
		<div className="divide-y-2 divide-ink border-y-2 border-ink">
			{items.map(([question, answer], place) => (
				<details
					key={question}
					name="questions"
					open={isFirstOpen && place === 0}
					className="group"
				>
					<summary className="flex min-h-17 items-center justify-between gap-5 py-3 font-display text-[1.3rem] leading-tight font-semibold [&::-webkit-details-marker]:hidden">
						{question}
						<svg
							aria-hidden
							viewBox="0 0 20 20"
							className="size-5 shrink-0 stroke-current transition-transform duration-300 group-open:rotate-45"
						>
							<path d="M10 2V18M2 10H18" strokeWidth="2.5" strokeLinecap="round" />
						</svg>
					</summary>
					<p className="pr-10 pb-6 [&_a]:font-semibold [&_a]:underline [&_a]:underline-offset-4">
						{answer}
					</p>
				</details>
			))}
		</div>
	);
}
