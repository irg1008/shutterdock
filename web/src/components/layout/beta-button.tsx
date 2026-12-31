import { useForm } from "@tanstack/react-form";
import { Link } from "@tanstack/react-router";
import { Dialog } from "radix-ui";
import { useState, useSyncExternalStore } from "react";

import { Button } from "#/components/ui/button";
import { isEmail, joinBeta } from "#/lib/beta";
import { BETA_HASH } from "#/lib/links";
import { m } from "#/paraglide/messages";
import { getLocale } from "#/paraglide/runtime";

function BetaForm({ onJoined }: { onJoined: () => void }) {
	const [hasFailed, setHasFailed] = useState(false);
	const form = useForm({
		defaultValues: { email: "" },
		onSubmit: async ({ value }) => {
			setHasFailed(false);
			try {
				await joinBeta({ data: { email: value.email, language: getLocale() } });
				onJoined();
			} catch {
				setHasFailed(true);
			}
		},
	});
	return (
		<form
			noValidate
			className="mt-6"
			onSubmit={(event) => {
				event.preventDefault();
				void form.handleSubmit();
			}}
		>
			<form.Field
				name="email"
				validators={{
					onSubmit: ({ value }) => (isEmail(value) ? undefined : m.beta_wrong()),
				}}
			>
				{(field) => {
					const problem = field.state.meta.errors[0] ?? (hasFailed ? m.beta_failed() : undefined);
					return (
						<>
							<label htmlFor={field.name} className="font-semibold">
								{m.beta_email()}
							</label>
							<input
								id={field.name}
								name={field.name}
								type="email"
								autoComplete="email"
								inputMode="email"
								value={field.state.value}
								onChange={(event) => field.handleChange(event.target.value)}
								onBlur={field.handleBlur}
								aria-invalid={!!problem}
								aria-describedby="beta-problem"
								className="mt-2 h-13.5 w-full rounded-2xl border-2 border-ink bg-white px-4 text-[1.0625rem] outline-none focus-visible:ring-3 focus-visible:ring-sun"
							/>
							<p
								id="beta-problem"
								role="alert"
								className="mt-2 font-medium text-[#a32b00] empty:hidden"
							>
								{problem}
							</p>
						</>
					);
				}}
			</form.Field>
			<form.Subscribe selector={(state) => state.isSubmitting}>
				{(isSubmitting) => (
					<Button type="submit" disabled={isSubmitting} className="mt-4 w-full disabled:opacity-60">
						{m.beta()}
					</Button>
				)}
			</form.Subscribe>
			<p className="mt-4 text-[0.9375rem] leading-normal">
				{m.beta_use()}{" "}
				<Dialog.Close asChild>
					<Link to="/privacy" className="font-semibold underline underline-offset-4">
						{m.privacy_link()}
					</Link>
				</Dialog.Close>
			</p>
		</form>
	);
}

/** An iPhone's keyboard covers the page without making it smaller, so the dialog has to be told what is left. */
function keepInSight(card: HTMLElement | null) {
	const seen = window.visualViewport;
	if (!card || !seen) return undefined;
	const fit = () => {
		// Someone zoomed in with two fingers, which is no keyboard.
		if (seen.scale > 1.01) return;
		card.style.setProperty("--seen-top", `${seen.offsetTop}px`);
		card.style.setProperty("--seen-height", `${seen.height}px`);
	};
	fit();
	seen.addEventListener("resize", fit);
	seen.addEventListener("scroll", fit);
	return () => {
		seen.removeEventListener("resize", fit);
		seen.removeEventListener("scroll", fit);
	};
}

const readHash = () => location.hash;
function onHash(changed: () => void) {
	addEventListener("hashchange", changed);
	return () => removeEventListener("hashchange", changed);
}

/**
 * Asks for an email. Later, a TestFlight link can take its place.
 * With `opensByLink`, sunpier.app/beta opens it. Only one per page, or two would open.
 */
export function BetaButton({ opensByLink = false }: { opensByLink?: boolean }) {
	const [hasJoined, setHasJoined] = useState(false);
	const hash = useSyncExternalStore(onHash, readHash, () => "");
	// The address decides until someone opens or closes it.
	const [isOpen, setIsOpen] = useState<boolean>();
	const change = (open: boolean) => {
		setIsOpen(open);
		// Closed is closed: loading the page again doesn't bring it back.
		if (!open && location.hash === BETA_HASH) {
			history.replaceState(history.state, "", location.pathname + location.search);
		}
	};
	return (
		<Dialog.Root open={isOpen ?? (opensByLink && hash === BETA_HASH)} onOpenChange={change}>
			<Dialog.Trigger asChild>
				<Button>{m.beta()}</Button>
			</Dialog.Trigger>
			<Dialog.Portal>
				<Dialog.Overlay className="dialog-shade fixed inset-0 z-50 bg-black/60 backdrop-blur-sm" />
				<Dialog.Content
					ref={keepInSight}
					className="dialog-card fixed left-1/2 z-50 w-[min(27rem,100%-2rem)] -translate-1/2 overflow-y-auto rounded-4xl bg-cream p-7 text-ink outline-none"
				>
					<Dialog.Title className="pr-10 text-[2rem] leading-none tracking-[-0.03em]">
						{hasJoined ? m.beta_done() : m.beta()}
					</Dialog.Title>
					<Dialog.Description className="mt-3 text-[1.0625rem]">
						{hasJoined ? m.beta_done_text() : m.beta_text()}
					</Dialog.Description>
					{!hasJoined && <BetaForm onJoined={() => setHasJoined(true)} />}
					<Dialog.Close
						aria-label={m.close()}
						className="absolute top-4 right-4 grid size-11 place-items-center rounded-full hover:bg-ink/10"
					>
						<svg aria-hidden viewBox="0 0 20 20" className="size-4.5 stroke-current">
							<path d="M3 3 17 17M17 3 3 17" strokeWidth="2.5" strokeLinecap="round" />
						</svg>
					</Dialog.Close>
				</Dialog.Content>
			</Dialog.Portal>
		</Dialog.Root>
	);
}
