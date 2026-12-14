import { expect, test } from "@playwright/test";

test("sample config discovers an isolated accessibility-first test", async ({ page }) => {
    await page.setContent("<main><h1>Template smoke check</h1></main>");
    await expect(page.getByRole("heading", { name: "Template smoke check" })).toBeVisible();
});
