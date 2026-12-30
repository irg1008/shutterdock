import { Link } from "@tanstack/react-router";

import { Page } from "#/components/layout/page";
import { Button } from "#/components/ui/button";
import { m } from "#/paraglide/messages";

export function NotFound() {
	return (
		<Page>
			<div className="shell pt-20 pb-32">
				<h1 className="text-huge">{m.missing_title()}</h1>
				<p className="mt-6 text-xl">{m.missing_text()}</p>
				<Button asChild variant="ink" className="mt-8">
					<Link to="/">{m.missing_home()}</Link>
				</Button>
			</div>
		</Page>
	);
}
