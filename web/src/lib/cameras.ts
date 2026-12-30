import { m } from "#/paraglide/messages";

/** What connects today. CAMERAS.md has every model, so change both. */
export const BRANDS = [
	{
		name: () => "Fujifilm",
		series: [m.series_x_compacts, m.series_x_mirrorless],
		tested: () => m.tested_with({ models: "X30" }),
	},
	{
		name: () => "Nikon",
		series: [m.series_d, m.series_nikon_1],
		tested: () => m.tested_with({ models: m.tested_nikon() }),
	},
	{
		name: () => "Panasonic",
		series: [() => "Lumix G"],
		tested: () => m.tested_with({ models: "GX8" }),
	},
	{ name: m.any_other, series: [m.from_card], tested: m.with_reader },
];

export const COMING = [
	["Canon", "EOS R, EOS, PowerShot"],
	["Sony", "Alpha, RX, ZV"],
	["Nikon", "Z"],
	["Panasonic", "Lumix S"],
	["OM System", "OM, Tough"],
	["Olympus", "OM-D, PEN, Tough"],
	["Leica", "M, Q, SL"],
	["GoPro", "HERO, MAX"],
	["DJI", "Osmo"],
] as const;
