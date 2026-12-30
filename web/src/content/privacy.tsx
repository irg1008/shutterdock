import type { ReactNode } from "react";

import { Facts } from "#/components/layout/article";
import type { Language } from "#/lib/language";
import { SUPPORT_EMAIL } from "#/lib/links";

const email = <a href={`mailto:${SUPPORT_EMAIL}`}>{SUPPORT_EMAIL}</a>;

export const PRIVACY_UPDATED = "2026-12-30";

/** docs/privacy.md says the same about the app. Change both. */
export const privacy: Record<Language, { title: string; heading: string; body: ReactNode }> = {
	en: {
		title: "Privacy",
		heading: "The app collects nothing about you.",
		body: (
			<>
				<p>There is no account, no advertising and no tracking.</p>
				<h2>The app</h2>
				<Facts
					items={[
						[
							"Photos and videos",
							"They go from your camera to your iPhone, over the camera's own wifi. They leave your iPhone only when you share them.",
						],
						["Edits, looks, notes and links to posts", "They stay on your iPhone."],
						["Settings", "They stay on your iPhone."],
						[
							"Emails to support",
							"They reach us with your address and what you write. The app adds its version, your iPhone model and iOS version, and you can delete that before sending. We only use it to answer you.",
						],
						[
							"Purchases",
							"Apple handles them with your Apple Account. We never see your name or how you pay.",
						],
						[
							"Crash reports",
							"Apple sends us these only if you turned on sharing with app developers in iOS Settings. They say what went wrong and on which iPhone model, not who you are.",
						],
						[
							"The test version, in TestFlight",
							"Apple shows us your iPhone model and iOS version, how often you opened the app, crashes, and the feedback you send. We see your name and email address if we invited you by email or you add them.",
						],
					]}
				/>
				<p>
					If you use iCloud Photos or iPhone backups, Apple keeps copies there under your own Apple
					Account, as with any other app. We never see them.
				</p>
				<h2>What the app asks for</h2>
				<ul>
					<li>
						<strong>Photos:</strong> to save what you download, sort it into albums, and save your
						edits.
					</li>
					<li>
						<strong>Local network:</strong> to reach your camera.
					</li>
				</ul>
				<p>You can change these at any time in iOS Settings.</p>
				<h2>If you delete the app</h2>
				<p>
					Your photos stay in Apple Photos. Settings, looks, notes and links are deleted with the
					app.
				</p>
				<h2>This website</h2>
				<p>
					It has no analytics, no advertising and no cookies. It opens in the language of your
					browser. The site runs on Cloudflare, which processes your IP address to deliver the pages
					and to keep attacks away.
				</p>
				<h2>The beta list</h2>
				<p>
					If you join the beta on this website, we keep your email address, your language and the
					date in a database at Cloudflare in the EU. We only use them to tell you when you can try
					the app. We delete them when the beta ends, or as soon as you ask.
				</p>
				<h2>Other places</h2>
				<p>
					Some links lead to GitHub or Apple, and a link you saved to a post opens the site of that
					post. Those sites have their own privacy rules.
				</p>
				<h2>If this changes</h2>
				<p>Any change is listed here, with its date, before the version that needs it comes out.</p>
				<h2>Questions</h2>
				<p>Write to {email}. You can also ask us to show you or delete the emails you sent us.</p>
			</>
		),
	},
	es: {
		title: "Privacidad",
		heading: "La app no recoge nada sobre ti.",
		body: (
			<>
				<p>No hay cuenta, ni publicidad, ni seguimiento.</p>
				<h2>La app</h2>
				<Facts
					items={[
						[
							"Fotos y vídeos",
							"Van de tu cámara a tu iPhone, por el wifi de la propia cámara. Solo salen de tu iPhone cuando las compartes.",
						],
						["Ediciones, looks, notas y enlaces a publicaciones", "Se quedan en tu iPhone."],
						["Ajustes", "Se quedan en tu iPhone."],
						[
							"Correos a soporte",
							"Nos llegan con tu dirección y lo que escribes. La app añade su versión, tu modelo de iPhone y la versión de iOS, y puedes borrarlo antes de enviar. Solo lo usamos para responderte.",
						],
						[
							"Compras",
							"Las gestiona Apple con tu cuenta de Apple. Nunca vemos tu nombre ni cómo pagas.",
						],
						[
							"Informes de fallos",
							"Apple solo nos los envía si has activado compartirlos con los desarrolladores en los Ajustes de iOS. Dicen qué falló y en qué modelo de iPhone, no quién eres.",
						],
						[
							"La versión de prueba, en TestFlight",
							"Apple nos muestra tu modelo de iPhone y la versión de iOS, cuántas veces abriste la app, los fallos y los comentarios que envías. Vemos tu nombre y tu correo si te invitamos por correo o si los añades.",
						],
					]}
				/>
				<p>
					Si usas Fotos en iCloud o copias de seguridad del iPhone, Apple guarda copias en tu propia
					cuenta de Apple, como con cualquier otra app. Nunca las vemos.
				</p>
				<h2>Qué permisos pide la app</h2>
				<ul>
					<li>
						<strong>Fotos:</strong> para guardar lo que descargas, ordenarlo en álbumes y guardar
						tus ediciones.
					</li>
					<li>
						<strong>Red local:</strong> para llegar a tu cámara.
					</li>
				</ul>
				<p>Puedes cambiarlos cuando quieras en los Ajustes de iOS.</p>
				<h2>Si borras la app</h2>
				<p>
					Tus fotos siguen en Fotos de Apple. Los ajustes, looks, notas y enlaces se borran con la
					app.
				</p>
				<h2>Esta web</h2>
				<p>
					No tiene analítica, ni publicidad, ni cookies. Se abre en el idioma de tu navegador. La
					web funciona en Cloudflare, que procesa tu dirección IP para entregar las páginas y evitar
					ataques.
				</p>
				<h2>La lista de la beta</h2>
				<p>
					Si te apuntas a la beta en esta web, guardamos tu correo, tu idioma y la fecha en una base
					de datos de Cloudflare en la UE. Solo los usamos para avisarte cuando puedas probar la
					app. Los borramos cuando termine la beta, o en cuanto nos lo pidas.
				</p>
				<h2>Otros sitios</h2>
				<p>
					Algunos enlaces llevan a GitHub o a Apple, y un enlace que guardaste a una publicación
					abre el sitio de esa publicación. Esos sitios tienen sus propias normas de privacidad.
				</p>
				<h2>Si esto cambia</h2>
				<p>
					Cualquier cambio aparece aquí, con su fecha, antes de que salga la versión que lo
					necesita.
				</p>
				<h2>Preguntas</h2>
				<p>Escribe a {email}. También puedes pedirnos ver o borrar los correos que nos enviaste.</p>
			</>
		),
	},
};
