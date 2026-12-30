import type { ReactNode } from "react";

import type { Language } from "#/lib/language";

type Support = {
	steps: readonly string[];
	still: ReactNode;
	answers: readonly (readonly [question: string, answer: ReactNode])[];
};

export const support: Record<Language, Support> = {
	en: {
		steps: [
			"Turn on the camera's wifi. The app shows where, under the three dots next to your camera.",
			"On the iPhone, open Settings, then Wi-Fi, and join the camera's network.",
			"If iOS says that there is no internet, stay connected. That's normal.",
			"Turn off any VPN.",
			"Go back to Sunpier and tap Connect. If the camera asks, accept there.",
		],
		still: (
			<>
				Still nothing? In iOS Settings, open Apps, then Sunpier, and check that{" "}
				<strong>Local Network</strong> is on.
			</>
		),
		answers: [
			[
				"Photos arrive small",
				<>
					On a Fujifilm camera, open the wireless settings and turn off{" "}
					<strong>RESIZE IMAGE FOR SMARTPHONE</strong>.
				</>,
			],
			[
				"My camera isn't on the list",
				<>
					Take the SD card out and import from it, which works with any camera. You can also{" "}
					<a href="/camera-report">tell us how yours did</a>, so that we can add it.
				</>,
			],
			[
				"I bought Pro, but it's locked",
				<>
					Open anything marked with the orange hook and tap <strong>Restore purchases</strong>. Use
					the same Apple Account that you bought it with.
				</>,
			],
			[
				"Refunds and cancelling",
				<>
					Apple handles both. Ask for a refund at{" "}
					<a href="https://reportaproblem.apple.com">reportaproblem.apple.com</a>. To cancel a
					subscription, open Settings on your iPhone, tap your name, then Subscriptions.
				</>,
			],
			[
				"Something is broken",
				<>
					Email us, or <a href="/problem">report it on GitHub</a> if you have an account there. Tell
					us what you did, what happened, and which camera you use. In the app, Settings has{" "}
					<strong>Contact support</strong>, which adds your version and iPhone model for you.
				</>,
			],
		],
	},
	es: {
		steps: [
			"Activa el wifi de la cámara. La app te dice dónde, en los tres puntos junto a tu cámara.",
			"En el iPhone, abre Ajustes, después Wi-Fi, y únete a la red de la cámara.",
			"Si iOS dice que no hay internet, sigue conectado. Es normal.",
			"Desactiva cualquier VPN.",
			"Vuelve a Sunpier y toca Conectar. Si la cámara pregunta, acepta en ella.",
		],
		still: (
			<>
				¿Sigue sin aparecer? En los Ajustes de iOS, abre Apps, después Sunpier, y comprueba que{" "}
				<strong>Red local</strong> está activado.
			</>
		),
		answers: [
			[
				"Las fotos llegan pequeñas",
				<>
					En una cámara Fujifilm, abre los ajustes inalámbricos y desactiva{" "}
					<strong>RESIZE IMAGE FOR SMARTPHONE</strong>.
				</>,
			],
			[
				"Mi cámara no está en la lista",
				<>
					Saca la tarjeta SD e importa desde ella, que funciona con cualquier cámara. También puedes{" "}
					<a href="/camera-report">contarnos cómo fue con la tuya</a> para que la añadamos.
				</>,
			],
			[
				"Compré Pro, pero sigue bloqueado",
				<>
					Abre cualquier cosa marcada con el anzuelo naranja y toca{" "}
					<strong>Restaurar compras</strong>. Usa la misma cuenta de Apple con la que lo compraste.
				</>,
			],
			[
				"Reembolsos y cancelaciones",
				<>
					Apple gestiona las dos cosas. Pide un reembolso en{" "}
					<a href="https://reportaproblem.apple.com">reportaproblem.apple.com</a>. Para cancelar una
					suscripción, abre Ajustes en tu iPhone, toca tu nombre y después Suscripciones.
				</>,
			],
			[
				"Algo no funciona",
				<>
					Escríbenos, o <a href="/problem">avisa en GitHub</a> si tienes cuenta allí. Cuéntanos qué
					hiciste, qué pasó y qué cámara usas. En los ajustes de la app,{" "}
					<strong>Contactar con soporte</strong> añade por ti la versión y el modelo de iPhone.
				</>,
			],
		],
	},
};
