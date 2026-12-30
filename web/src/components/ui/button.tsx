import { cva, type VariantProps } from "class-variance-authority";
import { Slot } from "radix-ui";
import type { ComponentProps } from "react";

import { cn } from "#/lib/utils";

const buttonVariants = cva(
	"inline-flex h-13.5 shrink-0 items-center justify-center rounded-full px-7 font-semibold whitespace-nowrap transition-[background-color,box-shadow,scale] duration-200 active:scale-[0.98]",
	{
		variants: {
			variant: {
				sun: "bg-sun text-ink hover:bg-[#ff8f3d]",
				cream: "bg-cream text-ink hover:bg-white",
				ink: "bg-ink text-cream hover:bg-[#3a2312]",
				outline: "text-cream inset-ring-2 inset-ring-[#75695c] hover:inset-ring-cream",
			},
		},
		defaultVariants: { variant: "sun" },
	},
);

export function Button({
	className,
	variant,
	asChild = false,
	...props
}: ComponentProps<"button"> & VariantProps<typeof buttonVariants> & { asChild?: boolean }) {
	const Comp = asChild ? Slot.Root : "button";
	return (
		<Comp data-slot="button" className={cn(buttonVariants({ variant, className }))} {...props} />
	);
}
