import { Button } from "#/components/ui/button";
import { SUPPORT_EMAIL } from "#/lib/links";
import { m } from "#/paraglide/messages";

/** Until testers get in through a TestFlight link, an email is the way in. */
export function BetaButton() {
	const subject = encodeURIComponent(m.beta_subject());
	const body = encodeURIComponent(m.beta_body());
	return (
		<Button asChild>
			<a href={`mailto:${SUPPORT_EMAIL}?subject=${subject}&body=${body}`}>{m.beta()}</a>
		</Button>
	);
}
