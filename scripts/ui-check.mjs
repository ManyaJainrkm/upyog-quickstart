// Uses the web app the way people do: a citizen files a complaint through the
// form, then the grievance officer finds it in their inbox.
// Saves a screenshot of each page to screenshots/ and exits 1 on any failure.
import { mkdirSync } from "node:fs";
import { chromium } from "playwright";

const base = process.env.BASE_URL || "http://localhost:8080";
const mobile = process.env.MOBILE || "9876543210";
const password = process.env.DEMO_PASSWORD;
if (!password) throw new Error("Set DEMO_PASSWORD. ./quickstart.sh login prints it.");

mkdirSync("screenshots", { recursive: true });
const browser = await chromium.launch();
let page;
let shots = 0;

async function newVisitor() {
  const context = await browser.newContext({ viewport: { width: 1280, height: 800 } });
  page = await context.newPage();
  page.setDefaultTimeout(20000);
  page.on("response", (r) => {
    if (r.status() >= 400) console.log(`    ${r.status()} ${r.request().method()} ${new URL(r.url()).pathname}`);
  });
}

async function open(path) {
  await page.goto(`${base}/upyog-ui${path}`, { waitUntil: "domcontentloaded", timeout: 60000 });
}

async function done(step) {
  await page.waitForTimeout(1500); // let the page settle for the screenshot
  await page.screenshot({ path: `screenshots/${String(++shots).padStart(2, "0")}-${step.toLowerCase().replace(/\W+/g, "-")}.png` });
  console.log(`ok  ${step}`);
}

// Picks an option from the nth dropdown on the page: the named one, or the first.
async function choose(nth, name) {
  await page.locator("input.employee-select-wrap--elipses:visible").nth(nth).click();
  const options = page.locator(".options-card > *:visible, .profile-dropdown--item:visible");
  await (name ? options.filter({ hasText: name }) : options).first().click();
}

// The UI wraps button labels in <header>, which hides them from getByRole.
const next = () => page.locator("button.submit-bar:visible:enabled").first().click();
const skip = () => page.getByText(/skip/i).last().click();
const at = (step) => page.waitForURL(`**/create-complaint/${step}`);

try {
  await newVisitor();
  await open("/citizen/login");
  await page.getByPlaceholder("Search your city").click();
  await page.getByText("City A", { exact: true }).last().click();
  await page.locator("input[type=tel]").fill(mobile);
  await done("Citizen login");
  await page.getByRole("button", { name: "Continue" }).click();
  await page.waitForURL("**/login/otp");
  await page.locator("input:visible").first().click();
  await page.keyboard.type("123456", { delay: 100 });
  await page.getByRole("button", { name: "Submit" }).click();
  await page.waitForURL((url) => !url.pathname.includes("/login"));
  await done("Citizen home");

  await open("/citizen/pgr/create-complaint/complaint-type");
  await choose(0, "Streetlights");
  await choose(1);
  await choose(2, "LOW");
  await done("Complaint type");
  await next();
  await at("map");
  await done("Complaint map");
  await skip();
  await at("pincode");
  await skip();
  await at("address");
  await choose(0, "City A");
  await choose(1);
  await done("Complaint address");
  await next();
  await at("landmark");
  await skip();
  await at("upload-photos");
  await skip();
  await at("additional-details");
  await page.locator("textarea").fill("The streetlight outside the school has been off for a week.");
  await done("Complaint details");
  await next();
  await at("response");
  const id = (await page.getByText(/PG-PGR-[\d-]+/).first().innerText()).match(/PG-PGR-[\d-]+/)[0];
  await done("Complaint filed");
  console.log(`    ${id}`);

  await open("/citizen/pgr/complaints");
  await page.getByText(id).first().waitFor();
  await done("My complaints");

  await newVisitor();
  await open("/employee/user/login");
  await page.locator("input[name=username]").fill("GRO");
  await page.locator("input[name=password]").fill(password);
  await page.getByPlaceholder("Search your city").click();
  await page.getByText("City A", { exact: true }).last().click();
  await page.getByRole("button", { name: "Continue" }).click();
  await page.waitForURL((url) => !url.pathname.includes("/login"));
  await page.getByText("Welcome, GRO").waitFor();
  await done("Staff home");

  await open("/employee/pgr/inbox");
  await page.getByText("Assigned to all").waitFor();
  await page.locator("input[type=radio]").nth(1).check({ force: true });
  await page.getByText(id).first().waitFor();
  await done("Staff inbox");
  console.log("The web app works.");
} catch (error) {
  console.log(`FAILED at ${page.url()}\n${error.message}`);
  const text = await page.innerText("body").catch(() => "");
  console.log(`Page text: ${text.replace(/\s+/g, " ").slice(0, 900)}`);
  const controls = page.locator("input:visible, button:visible");
  console.log((await controls.evaluateAll((all) => all.map((e) => e.outerHTML.replace(/ value="[^"]*"/, "").slice(0, 160)))).join("\n"));
  await page.screenshot({ path: "screenshots/failed.png" });
  process.exitCode = 1;
} finally {
  await browser.close();
}
