// The sign-in sheet: Apple, Google, email or a wallet you already have.
import { html, nothing } from "lit-html";
import { signedIn } from "./account";
import { update } from "./app";
import { apple, google, icon, mark } from "./icons";
import type { Session, Found } from "./trading";

type Step = "choose" | "email" | "code" | "wallets" | "busy";
const v = { step: "choose" as Step, open: false, email: "", problem: "", busy: "", found: [] as Found[] };
const box = () => document.querySelector<HTMLDialogElement>("#sign")!;
const code = () => import("./trading");

export function signIn() {
  Object.assign(v, { open: true, step: "choose", problem: "" });
  update();
  if (!box().open) box().showModal();
  code();
}
const close = () => { v.open = false; if (box().open) box().close(); update(); };
box().addEventListener("close", () => { if (v.open) { v.open = false; update(); } });
box().addEventListener("click", (e) => { if (e.target === box()) close(); });

/** One way in at a time; a failure says so and leaves you where you were. */
async function run(words: string, back: Step, job: () => Promise<Session | void>) {
  Object.assign(v, { step: "busy", busy: words, problem: "" });
  update();
  try {
    const s = await job();
    if (s) { await signedIn(s); close(); }
  } catch (error) {
    v.step = back;
    v.problem = (error as Error).message;
  }
  update();
}
const social = (provider: "google" | "apple") => run(`Opening ${provider === "google" ? "Google" : "Apple"}`, "choose", async () => { location.assign(await (await code()).socialURL(provider)); });
const wallets = () => run("Looking for wallets", "choose", async () => {
  v.found = await (await code()).findWallets();
  if (!v.found.length) throw new Error("No wallet found in this browser. Install one, or sign in another way.");
  v.step = "wallets";
});

export function signInDialog() {
  if (!v.open) return nothing;
  return html`<div class="sheet"><button class="x" aria-label="Close" @click=${close}>${icon("close", 22)}</button>${mark(44, 62)}
    ${v.step === "busy" ? html`<h2>${v.busy}</h2><p class="quiet">This takes a few seconds.</p><i class="wait"></i>` : v.step === "email" ? html`<h2>What’s your email?</h2>
      <form @submit=${(e: SubmitEvent) => { e.preventDefault(); v.email = String(new FormData(e.target as HTMLFormElement).get("email")).trim(); run("Sending your code", "email", async () => { await (await code()).sendCode(v.email); v.step = "code"; }); }}>
        <input name="email" type="email" required autocomplete="email" placeholder="you@example.com" aria-label="Email" .value=${v.email} autofocus /><button class="hold plain">Send code</button></form>`
      : v.step === "code" ? html`<h2>Check your email.</h2><p class="quiet">We sent a six-digit code to ${v.email}.</p>
      <form @submit=${(e: SubmitEvent) => { e.preventDefault(); const c = String(new FormData(e.target as HTMLFormElement).get("code")).trim(); run("Opening your account", "code", async () => (await code()).withCode(v.email, c)); }}>
        <input name="code" inputmode="numeric" pattern="[0-9]{6}" maxlength="6" required autocomplete="one-time-code" placeholder="000000" aria-label="Six-digit code" autofocus /><button class="hold plain">Sign in</button></form>`
      : v.step === "wallets" ? html`<h2>Choose your wallet.</h2><div class="ways">${v.found.map((w) => html`<button @click=${() => run(`Confirm in ${w.name}`, "wallets", async () => (await code()).withWallet(w))}>${w.icon ? html`<img src=${w.icon} alt="" width="22" height="22" />` : icon("bag", 20)}${w.name}</button>`)}</div>`
      : html`<h2>Sign in to Pulse.</h2><p class="quiet">Use what you use in the iPhone app, and it’s the same account.</p>
      <div class="ways"><button class="dark" @click=${() => social("apple")}>${apple}Continue with Apple</button><button @click=${() => social("google")}>${google}Continue with Google</button><button @click=${() => { v.step = "email"; v.problem = ""; update(); }}>${icon("mail")}Continue with email</button></div>
      <p class="or">Already trade on Polymarket?</p><div class="ways"><button @click=${wallets}>${icon("bag")}Connect your wallet</button></div>`}
    ${v.problem ? html`<p class="err" role="alert">${v.problem}</p>` : nothing}
    ${v.step === "choose" || v.step === "busy" ? html`<p class="fine">Pulse never holds your money. By continuing you agree to the <a href="/terms" target="_blank">Terms</a> and <a href="/privacy" target="_blank">Privacy Policy</a>.</p>` : html`<button class="more" @click=${() => { v.step = "choose"; v.problem = ""; update(); }}>Back</button>`}</div>`;
}
