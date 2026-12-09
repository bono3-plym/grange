import { type CropId, CROPS, STANDARD_CROPS } from "../../shared/crops";

/** One finished item per crop, thirty seconds each. */
export const BREW_CYCLE_MS = 30_000;
export const BREW_MAX_STACK = 99;
/** A normal crop-card click loads one; Shift loads ten. */
export const BREW_CLICK_COUNT = 1;
export const BREW_SHIFT_COUNT = 10;

/** Crop -> finished drink or potion id. */
export const BREW_RECIPES: Partial<Record<CropId, string>> = {
	wheat: "beer",
	tomato: "tomato_juice",
	lettuce: "lettuce_juice",
	midas_wheat: "growth_potion",
	frost_lettuce: "capital_gain_potion",
	sunburst_tomato: "speed_potion",
};

export const BREW_EXPLANATION =
	"Load one crop stack, then the brewery makes one item every 30 seconds. Wheat becomes beer, tomatoes become tomato juice, lettuce becomes lettuce juice, Midas Wheat becomes a Growth Potion, Frost-Crisp Lettuce becomes a Capital Gain Potion, and Sun-Burst Tomato becomes a Speed Potion. Every finished item has a 2% chance to add a Luck Potion.";

/** Standard crops first, then the rare varieties used for potions. */
export const BREW_CROP_ORDER: CropId[] = [
	...STANDARD_CROPS,
	...(Object.keys(CROPS) as CropId[]).filter(
		(id) => !STANDARD_CROPS.includes(id),
	),
];

/** How far from the brewery's base the owner can stand and still open it. */
export const BREWERY_REACH = 150;

export function withinBreweryReach(
	player: { x: number; y: number },
	brewery: { x: number; y: number },
	reach = BREWERY_REACH,
): boolean {
	return Math.hypot(player.x - brewery.x, player.y - brewery.y) <= reach;
}

/** `H:MM:SS` for a countdown, or `00:00` once it is finished. */
export function formatBrewCountdown(remainingMs: number): string {
	const total = Math.max(0, Math.ceil(remainingMs / 1000));
	const hours = Math.floor(total / 3600);
	const minutes = Math.floor((total % 3600) / 60);
	const seconds = total % 60;
	const tail = `${String(minutes).padStart(2, "0")}:${String(seconds).padStart(2, "0")}`;
	return hours > 0 ? `${hours}:${tail}` : tail;
}

/** How many crops a card click loads: ten while Shift is held. */
export function brewClickCount(shiftKey: boolean): number {
	return shiftKey ? BREW_SHIFT_COUNT : BREW_CLICK_COUNT;
}
