import { mkdirSync } from "node:fs";
import { chromium } from "playwright";
const base = process.env.BASE_URL || "http://localhost:8080";
mkdirSync("screenshots", { recursive: true });
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1280, height: 800 } });
page.on("response", (r) => { if (r.status() >= 400) console.log(r.status(), r.request().method(), r.url().slice(0, 160)); });
page.on("pageerror", (e) => console.log("page error:", e.message.slice(0, 200)));
let n = 0;
const shot = async (name) => { await page.waitForTimeout(5000); await page.screenshot({ path: `screenshots/${++n}-${name}.png` }); console.log("==", name, page.url(), (await page.innerText("body")).replace(/\s+/g, " ").slice(0, 300)); };
for (const [name, path] of [["home", "/upyog-ui/citizen"], ["citizen-login", "/upyog-ui/citizen/login"], ["staff-login", "/upyog-ui/employee/user/login"]]) {
  await page.goto(base + path, { waitUntil: "domcontentloaded", timeout: 60000 });
  await shot(name);
}
console.log(await page.locator("input,button,select").evaluateAll((els) => els.map((e) => e.outerHTML.slice(0, 160))));
await browser.close();
