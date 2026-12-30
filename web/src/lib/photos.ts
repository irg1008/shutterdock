/** The film looks of the app, in its order. Their photos come from scripts/looks.py. */
export const LOOKS = [
	{ id: "harbor", name: "Harbor" },
	{ id: "postcard", name: "Postcard" },
	{ id: "matinee", name: "Matinee" },
	{ id: "attic", name: "Attic" },
	{ id: "daybreak", name: "Daybreak" },
	{ id: "night-bus", name: "Night Bus" },
	{ id: "newsprint", name: "Newsprint" },
	{ id: "silver", name: "Silver" },
] as const;

type PhotoId = (typeof LOOKS)[number]["id"] | "original" | "front" | "strips";

/** "front" is the photo without its sky. "strips" has a piece of every look side by side. */
export function photo(id: PhotoId) {
	return {
		src: `/photos/${id}.webp`,
		srcSet: `/photos/${id}-700.webp 700w, /photos/${id}.webp 1400w`,
		width: 1400,
		height: id === "strips" ? 700 : 1531,
	};
}
