import { expect, test } from "bun:test";

import { hint } from "./hint";

test("an address shows only its first letters and its ending", () => {
	expect(hint("tester@example.com")).toBe("t***@e***.com");
	expect(hint("a@mail.example.co.uk")).toBe("a***@m***.uk");
});
