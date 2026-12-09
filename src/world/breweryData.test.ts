import { describe, expect, it } from "vitest";
import {
	BREW_RECIPES,
	brewClickCount,
	formatBrewCountdown,
	withinBreweryReach,
} from "./breweryData";

describe("brewery data", () => {
	it("maps every crop to its finished drink or potion", () => {
		expect(BREW_RECIPES).toEqual({
			wheat: "beer",
			tomato: "tomato_juice",
			lettuce: "lettuce_juice",
			midas_wheat: "growth_potion",
			frost_lettuce: "capital_gain_potion",
			sunburst_tomato: "speed_potion",
		});
	});

	it("formats the 30-second cycle countdown", () => {
		expect(formatBrewCountdown(30_000)).toBe("00:30");
		expect(formatBrewCountdown(59_000)).toBe("00:59");
		expect(formatBrewCountdown(0)).toBe("00:00");
	});

	it("loads one crop per click and ten with Shift", () => {
		expect(brewClickCount(false)).toBe(1);
		expect(brewClickCount(true)).toBe(10);
	});

	it("only opens the brewery from nearby", () => {
		expect(withinBreweryReach({ x: 400, y: 500 }, { x: 400, y: 400 })).toBe(
			true,
		);
		expect(withinBreweryReach({ x: 900, y: 500 }, { x: 400, y: 400 })).toBe(
			false,
		);
	});
});
