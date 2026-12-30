/** The public part of design/brand. A test compares the colors and files with it. */
export const COLORS = [
	{ name: "Sun", hex: "#ff7a1a", isDark: false },
	{ name: "Cream", hex: "#fff3e0", isDark: false },
	{ name: "Night", hex: "#14100c", isDark: true },
	{ name: "Ink", hex: "#1b0e04", isDark: true },
	{ name: "Peach", hex: "#ffc896", isDark: false },
	{ name: "Ember", hex: "#a32b00", isDark: true },
] as const;

export const ICONS = [
	"transfer",
	"import",
	"light",
	"looks",
	"edit",
	"copy",
	"frame",
	"posts",
	"private",
] as const;

type Pair = readonly [string, string];

type Brand = {
	title: string;
	download: string;
	rules: readonly Pair[];
	logo: {
		title: string;
		text: string;
		uses: readonly [string, string, string, string, string, string];
		no: string;
		mistakes: readonly [string, string, string, string];
		file: string;
	};
	color: {
		title: string;
		text: string;
		uses: Record<(typeof COLORS)[number]["name"], string>;
		copy: string;
		copied: string;
	};
	type: { title: string; text: string; display: string; sans: string; app: string };
	icons: {
		title: string;
		text: string;
		names: Record<(typeof ICONS)[number], string>;
		pro: string;
	};
	photos: { title: string; text: string; before: string; after: string };
	words: { title: string; text: string; yes: string; no: string; examples: readonly Pair[] };
	rest: { title: string; items: readonly Pair[] };
	live: { title: string; text: string };
	press: { title: string; text: string };
};

export const brand: Record<"en" | "es", Brand> = {
	en: {
		title: "How Sunpier looks.",
		download: "Download the logos",
		rules: [
			["The photo comes first.", "Everything else is quieter than the photo."],
			["One orange.", "It marks one thing: what to press, or the dot on the i."],
			["The real app.", "Real screens and real photos, never a made-up one."],
			["Say it short.", "One idea, few words, no hype."],
		],
		logo: {
			title: "Logo",
			text: "The name goes in wide places and the boat in square ones. Use both where people don't know Sunpier yet. Leave free space around it, as wide as the letter n. In a text, write Sunpier, with a lowercase p.",
			uses: [
				"Name on dark",
				"Name on light",
				"Name on orange",
				"Boat",
				"Boat and name",
				"One above the other",
			],
			no: "Please don't",
			mistakes: ["Tilt it", "Stretch it", "Change its color", "Type it in a font"],
			file: "Download {name} as SVG",
		},
		color: {
			title: "Color",
			text: "A pier in the evening: one warm orange, dark browns, and cream in place of white. Blue and green come from the photos. Tap a color to copy it.",
			uses: {
				Sun: "The dot on the i, and the button to press",
				Cream: "Light background, and text on dark",
				Night: "Dark background",
				Ink: "Text on cream and on orange",
				Peach: "Second color of the icons",
				Ember: "Orange words on cream, and errors",
			},
			copy: "Copy {hex}",
			copied: "Copied",
		},
		type: {
			title: "Type",
			text: "Two fonts from one family, both free to use. Sentences start with a capital letter and go on in small ones: no all caps.",
			display: "Headlines. Heavy and tight.",
			sans: "Everything else outside the app.",
			app: "Inside the app, Apple's own font, so text grows with your settings.",
		},
		icons: {
			title: "Icons",
			text: "Each icon means one thing and stands next to a word. The app itself uses Apple's symbols.",
			names: {
				transfer: "Transfer",
				import: "Import",
				light: "Light",
				looks: "Looks",
				edit: "Edit",
				copy: "Copy",
				frame: "Frame",
				posts: "Posts",
				private: "Private",
			},
			pro: "The fishing hook marks what needs Sunpier Pro, and nothing else.",
		},
		photos: {
			title: "Photos",
			text: "Real photos by real people. Before and after is always the same photo twice, and the edit is one that the app can do.",
			before: "As it was taken",
			after: "Edited with the look Matinee, part of Pro",
		},
		words: {
			title: "Words",
			text: "Sunpier talks like a friend who takes photos: plain, short and sure of itself.",
			yes: "Yes",
			no: "No",
			examples: [
				["From camera to post.", "The ultimate all-in-one photo solution"],
				["Get all new photos", "Synchronize media assets"],
				["The camera went to sleep. Turn it on and try again.", "Error: connection failed"],
			],
		},
		rest: {
			title: "Motion and layout",
			items: [
				[
					"Quick, then still",
					"Things move for about a quarter of a second, from where they are to where they go.",
				],
				[
					"Nothing moves by itself",
					"No pulsing, no bouncing, and nothing that plays while a page opens.",
				],
				["One message at a time", "If it needs a second headline, it's a second picture."],
				["Room around the photo", "No boxes inside boxes. Empty space makes a photo look better."],
			],
		},
		live: {
			title: "Always up to date",
			text: "Every file here keeps its address. This one lists the colors, sizes, fonts and logos for other apps and sites to read.",
		},
		press: {
			title: "Writing about Sunpier?",
			text: "You're welcome to use the logos and pictures of this page for it. The name and the logo stand for this app, so another app needs its own. For anything else, write to us.",
		},
	},
	es: {
		title: "Así es Sunpier.",
		download: "Descargar los logos",
		rules: [
			["Primero, la foto.", "Todo lo demás llama menos la atención que la foto."],
			["Un solo naranja.", "Marca una sola cosa: lo que hay que pulsar o el punto de la i."],
			["La app de verdad.", "Pantallas y fotos reales, nunca inventadas."],
			["Dilo en corto.", "Una idea, pocas palabras y nada de exagerar."],
		],
		logo: {
			title: "Logo",
			text: "El nombre va en sitios anchos y el barco en los cuadrados. Usa los dos donde aún no conozcan Sunpier. Deja un espacio libre alrededor, tan ancho como la letra n. En un texto, escribe Sunpier, con la p minúscula.",
			uses: [
				"Nombre sobre oscuro",
				"Nombre sobre claro",
				"Nombre sobre naranja",
				"Barco",
				"Barco y nombre",
				"Uno encima del otro",
			],
			no: "Por favor, no",
			mistakes: ["Lo inclines", "Lo estires", "Le cambies el color", "Lo escribas con otra letra"],
			file: "Descargar {name} en SVG",
		},
		color: {
			title: "Color",
			text: "Un muelle al atardecer: un naranja cálido, marrones oscuros y crema en lugar de blanco. El azul y el verde los ponen las fotos. Toca un color para copiarlo.",
			uses: {
				Sun: "El punto de la i y el botón que hay que pulsar",
				Cream: "Fondo claro y texto sobre oscuro",
				Night: "Fondo oscuro",
				Ink: "Texto sobre crema y sobre naranja",
				Peach: "Segundo color de los iconos",
				Ember: "Palabras naranjas sobre crema y errores",
			},
			copy: "Copiar {hex}",
			copied: "Copiado",
		},
		type: {
			title: "Letra",
			text: "Dos letras de la misma familia, las dos de uso libre. Las frases empiezan con mayúscula y siguen en minúscula: nada de TODO EN MAYÚSCULAS.",
			display: "Titulares. Gruesa y apretada.",
			sans: "Todo lo demás fuera de la app.",
			app: "Dentro de la app, la letra de Apple, para que el texto crezca con tus ajustes.",
		},
		icons: {
			title: "Iconos",
			text: "Cada icono significa una sola cosa y va junto a una palabra. La app usa los símbolos de Apple.",
			names: {
				transfer: "Pasar fotos",
				import: "Importar",
				light: "Luz",
				looks: "Estilos",
				edit: "Editar",
				copy: "Copiar",
				frame: "Marco",
				posts: "Publicadas",
				private: "Privado",
			},
			pro: "El anzuelo marca lo que necesita Sunpier Pro, y nada más.",
		},
		photos: {
			title: "Fotos",
			text: "Fotos reales de personas reales. El antes y el después son siempre la misma foto, y la edición se puede hacer con la app.",
			before: "Tal como se hizo",
			after: "Editada con el estilo Matinee, parte de Pro",
		},
		words: {
			title: "Palabras",
			text: "Sunpier habla como un amigo que hace fotos: claro, breve y seguro.",
			yes: "Sí",
			no: "No",
			examples: [
				["Captura. Edita. Publica.", "La solución fotográfica definitiva todo en uno"],
				["Traer las fotos nuevas", "Sincronizar recursos multimedia"],
				["La cámara se ha dormido. Enciéndela y prueba otra vez.", "Error: conexión fallida"],
			],
		},
		rest: {
			title: "Movimiento y diseño",
			items: [
				[
					"Rápido y luego quieto",
					"Las cosas se mueven un cuarto de segundo, de donde están a donde van.",
				],
				[
					"Nada se mueve solo",
					"Sin latidos, sin rebotes y sin nada que se anime al abrir una página.",
				],
				["Un mensaje cada vez", "Si hace falta un segundo titular, hace falta otra imagen."],
				[
					"Espacio para la foto",
					"Nada de cajas dentro de cajas. El espacio vacío favorece a las fotos.",
				],
			],
		},
		live: {
			title: "Siempre al día",
			text: "Cada archivo de esta página conserva su dirección. Esta reúne los colores, tamaños, letras y logos para que otras apps y webs los lean.",
		},
		press: {
			title: "¿Escribes sobre Sunpier?",
			text: "Puedes usar para ello los logos y las imágenes de esta página. El nombre y el logo son de esta app, así que otra necesita los suyos. Para cualquier otra cosa, escríbenos.",
		},
	},
};
