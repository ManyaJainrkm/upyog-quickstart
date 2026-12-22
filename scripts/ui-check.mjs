import { mkdirSync } from "node:fs";
import { chromium } from "playwright";
const base = process.env.BASE_URL || "http://localhost:8080";
mkdirSync("screenshots", { recursive: true });
const browser = await chromium.launch();
let n = 0, page;
const fresh = async () => {
  page = await (await browser.newContext({ viewport: { width: 1280, height: 800 } })).newPage();
  page.setDefaultTimeout(10000);
  page.on("response", (r) => { if (r.status() >= 400) console.log("  ", r.status(), r.request().method(), r.url().slice(0, 170)); });
  page.on("pageerror", (e) => console.log("   page error:", e.message.slice(0, 200)));
};
const shot = async (name) => {
  await page.waitForTimeout(5000);
  await page.screenshot({ path: `screenshots/${++n}-${name}.png` });
  console.log("==", name, page.url(), "|", (await page.innerText("body")).replace(/\s+/g, " ").slice(0, 400));
  console.log((await page.locator("input:visible,button:visible,select:visible").evaluateAll((els) => els.map((e) => e.outerHTML.slice(0, 170)))).join("\n"));
};
const go = async (name, path) => { await page.goto(base + path, { waitUntil: "domcontentloaded", timeout: 60000 }); await shot(name); };
const attempt = async (name, fn) => { try { await fn(); } catch (e) { console.log("!! ", name, e.message.slice(0, 400)); } };
await fresh();
await attempt("citizen", async () => {
  await go("home", "/upyog-ui/citizen");
  await go("citizen-login", "/upyog-ui/citizen/login");
  await page.locator("input[name=mobileNumber]").fill(process.env.MOBILE || "9876543210");
  for (const box of await page.locator("input[type=checkbox]").all()) await box.check({ force: true });
  await shot("citizen-login-filled");
  await page.locator("button[type=submit], .submit-bar").first().click();
  await shot("citizen-otp");
  await page.locator(".input-otp, input[maxlength='1']").first().click();
  await page.keyboard.type("123456");
  await page.locator("button[type=submit], .submit-bar").first().click();
  await shot("citizen-home");
  await go("my-complaints", "/upyog-ui/citizen/pgr/complaints");
  await go("new-complaint", "/upyog-ui/citizen/pgr/create-complaint/complaint-type");
});
await fresh();
await attempt("staff", async () => {
  await go("staff-login", "/upyog-ui/employee/user/login");
  await page.locator("input[name=username]").fill("GRO");
  await page.locator("input[name=password]").fill(process.env.DEMO_PASSWORD);
  await page.locator(".select input, input[name=city]").last().click();
  await shot("staff-city");
  await page.getByText(/City ?A/i).last().click();
  await page.locator("button[type=submit], .submit-bar").first().click();
  await shot("staff-home");
  await go("staff-inbox", "/upyog-ui/employee/pgr/inbox");
});
await browser.close();
