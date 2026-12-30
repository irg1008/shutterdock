import type { ReactNode } from "react";

import type { Language } from "#/lib/language";
import { SUPPORT_EMAIL } from "#/lib/links";

const email = <a href={`mailto:${SUPPORT_EMAIL}`}>{SUPPORT_EMAIL}</a>;
const EULA = "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/";

export const TERMS_UPDATED = "2026-12-30";

export const terms: Record<Language, { title: string; body: ReactNode }> = {
	en: {
		title: "Terms",
		body: (
			<>
				<p>
					Sunpier from the App Store comes with{" "}
					<a href={EULA}>Apple's standard license agreement</a>. It is the agreement between you and
					us. The points below explain it in plain words and add what is specific to Sunpier.
				</p>
				<h2>Your photos</h2>
				<p>They are yours. We never receive them and claim no rights to them.</p>
				<h2>Sunpier Pro</h2>
				<ul>
					<li>The app shows what Pro includes, its price and how long it lasts before you buy.</li>
					<li>Apple charges your Apple Account when you confirm.</li>
					<li>
						A subscription renews by itself unless you cancel at least 24 hours before the current
						period ends. You can cancel in the settings of your Apple Account, and you keep Pro
						until the period ends.
					</li>
					<li>What you buy once stays yours and never renews.</li>
					<li>Refunds go through Apple.</li>
				</ul>
				<p>Your rights as a consumer in your country always apply, whatever these terms say.</p>
				<h2>Cameras</h2>
				<p>
					We test with real cameras and list what works. We can't promise that every camera works,
					or that it still will after its maker changes its software. Keep photos on the card until
					you have checked your copies.
				</p>
				<h2>The source code</h2>
				<p>
					The <a href="/source">code on GitHub</a> has its own license, which doesn't allow
					commercial use.
				</p>
				<h2>Questions</h2>
				<p>Write to {email}.</p>
			</>
		),
	},
	es: {
		title: "Condiciones",
		body: (
			<>
				<p>
					Sunpier, desde el App Store, usa el{" "}
					<a href={EULA}>contrato de licencia estándar de Apple</a> (en inglés). Es el acuerdo entre
					tú y nosotros. Los puntos siguientes lo explican con palabras sencillas y añaden lo propio
					de Sunpier.
				</p>
				<h2>Tus fotos</h2>
				<p>Son tuyas. Nunca las recibimos ni reclamamos derechos sobre ellas.</p>
				<h2>Sunpier Pro</h2>
				<ul>
					<li>La app te enseña qué incluye Pro, su precio y cuánto dura antes de comprar.</li>
					<li>Apple cobra en tu cuenta de Apple cuando confirmas.</li>
					<li>
						Una suscripción se renueva sola si no la cancelas al menos 24 horas antes de que acabe
						el periodo. Puedes cancelarla en los ajustes de tu cuenta de Apple, y conservas Pro
						hasta que acabe el periodo.
					</li>
					<li>Lo que compras una vez es tuyo y nunca se renueva.</li>
					<li>Los reembolsos se piden a Apple.</li>
				</ul>
				<p>
					Tus derechos como consumidor en tu país se aplican siempre, digan lo que digan estas
					condiciones.
				</p>
				<h2>Cámaras</h2>
				<p>
					Probamos con cámaras reales y publicamos lo que funciona. No podemos prometer que
					funcionen todas, ni que lo sigan haciendo si su fabricante cambia el software. Conserva
					las fotos en la tarjeta hasta comprobar tus copias.
				</p>
				<h2>El código fuente</h2>
				<p>
					El <a href="/source">código en GitHub</a> tiene su propia licencia, que no permite el uso
					comercial.
				</p>
				<h2>Preguntas</h2>
				<p>Escribe a {email}.</p>
			</>
		),
	},
};
