// Signing in and trading, loaded only when someone asks for either.
//
// No key is ever held here. A Pulse account signs inside Privy's own frame; a
// connected wallet signs in the wallet, order by order. The relay pays for
// setting an account up, and never sees a key.
import { createSecureClient, forkEnvironmentConfig, OrderSide, production } from "@polymarket/client";
import { signerFrom } from "@polymarket/client/viem";
import Privy, { getEntropyDetailsFromUser, getUserEmbeddedEthereumWallet, LocalStorage } from "@privy-io/js-sdk-core";
import { createWalletClient, custom, getAddress, type EIP1193Provider } from "viem";
import { polygon } from "viem/chains";
import { BUILDER, json } from "./api";

export type Provider = "google" | "apple";
export type Ticket = { token: string; act: "buy" | "sell"; kind: "market" | "limit"; price: number; cash: number; shares: number; tick: number };
export type Filled = { shares: number; cash: number; resting: boolean };
export type Waiting = { id: string; act: "buy" | "sell"; outcome: string; price: number; size: number; filled: number };
export type Session = { wallet: string; asks: boolean; place(t: Ticket): Promise<Filled>; orders(): Promise<Waiting[]>; cancel(id: string): Promise<void>; signOut(): Promise<void> };
export type Found = { name: string; icon: string; provider: EIP1193Provider };

const RELAY = import.meta.env.PUBLIC_RELAY || "https://pulse-relay.pulse-markets.workers.dev/relayer";
// A public name, the same one the iPhone app uses, so it's the same account.
// The app's own client ID is left out: Privy refuses it on a website.
const PRIVY_APP = "cmsbwsnga00850djswm4pnpj7";
const PRIVY_HOME = "https://auth.privy.io";

/** An error in words a person can act on. The cause stays attached. */
const say = (words: string, cause?: unknown) => new Error(words, { cause });
const remember = (on: boolean) => { try { on ? localStorage.setItem("pulse.in", "1") : localStorage.removeItem("pulse.in"); } catch { /* private window */ } };

let ready: Promise<Privy> | null = null;
/** Privy, with its signing frame attached. */
function privy(): Promise<Privy> {
  ready ??= (async () => {
    const p = new Privy({ appId: PRIVY_APP, storage: new LocalStorage(), supportedChains: [polygon], sessions: { cookieWriteBehavior: "never" } });
    await p.initialize();
    const frame = document.createElement("iframe");
    frame.hidden = true;
    frame.title = "Privy, which keeps your account’s key";
    frame.src = p.embeddedWallet.getURL();
    addEventListener("message", (e) => { if (e.origin === PRIVY_HOME && e.source === frame.contentWindow) p.embeddedWallet.onMessage(e.data); });
    document.body.append(frame);
    p.setMessagePoster({ postMessage: (message, origin, transfer) => frame.contentWindow?.postMessage(message, origin === "*" ? PRIVY_HOME : origin, transfer ? [transfer] : []), reload: () => { frame.src = p.embeddedWallet.getURL(); } });
    return p;
  })();
  ready.catch(() => { ready = null; });
  return ready;
}

export async function sendCode(email: string) {
  try { await (await privy()).auth.email.sendCode(email); } catch (e) { throw say("That code couldn’t be sent. Check the address and try again.", e); }
}
export async function withCode(email: string, code: string) {
  const p = await privy();
  try { await p.auth.email.loginWithCode(email, code); } catch (e) { throw say("That code didn’t work. Check it, or ask for a new one.", e); }
  return embedded(p);
}
export async function socialURL(provider: Provider): Promise<string> {
  try {
    const { url } = await (await privy()).auth.oauth.generateURL(provider, `${location.origin}/trade`);
    if (new URL(url).protocol !== "https:") throw new Error("not a safe address");
    return url;
  } catch (e) { throw say("That sign-in couldn’t open. Try again, or use your email.", e); }
}

/** Back from Google or Apple with a code, or still signed in from last time. */
export async function resume(back: { code: string; state: string; provider: Provider } | null): Promise<Session | null> {
  const p = await privy();
  if (back) {
    try { await p.auth.oauth.loginWithCode(back.code, back.state, back.provider || undefined); } catch (e) { throw say("That sign-in didn’t finish. Try again.", e); }
    return embedded(p);
  }
  if (!(await p.getAccessToken())) { remember(false); return null; }
  const { user } = await p.user.get();
  // A connected wallet asks you itself each time, so it is connected again by hand.
  return getUserEmbeddedEthereumWallet(user) ? embedded(p) : null;
}

/** The Pulse account: its key was made by Privy and only Privy can use it. */
async function embedded(p: Privy): Promise<Session> {
  let { user } = await p.user.get();
  if (!getUserEmbeddedEthereumWallet(user)) ({ user } = (await p.embeddedWallet.createEthereumWallet({})).user);
  const wallet = getUserEmbeddedEthereumWallet(user), entropy = getEntropyDetailsFromUser(user);
  if (!wallet || !entropy) throw say("Your account couldn’t be opened. Try again in a moment.");
  const provider = await p.embeddedWallet.getEthereumProvider({ wallet, ...entropy });
  return open(p, provider as unknown as EIP1193Provider, wallet.address, false);
}

/** Every wallet this browser has, by the standard they announce themselves with. */
export async function findWallets(): Promise<Found[]> {
  const found = new Map<string, Found>();
  const hear = (e: any) => {
    const { info, provider } = e.detail ?? {};
    if (info?.uuid && provider) found.set(info.uuid, { name: String(info.name).slice(0, 40), icon: /^data:image\//.test(info.icon) ? info.icon : "", provider });
  };
  addEventListener("eip6963:announceProvider", hear);
  dispatchEvent(new Event("eip6963:requestProvider"));
  await new Promise((r) => setTimeout(r, 300));
  removeEventListener("eip6963:announceProvider", hear);
  const old = (window as any).ethereum;
  if (!found.size && old) found.set("old", { name: "Browser wallet", icon: "", provider: old });
  return [...found.values()];
}
export async function withWallet({ provider, name }: Found): Promise<Session> {
  const p = await privy();
  let address: string;
  try {
    const [first] = await provider.request({ method: "eth_requestAccounts" });
    address = getAddress(first);
    // Signing in proves the wallet is yours. It can't move anything.
    const wallet = { address, chainId: "eip155:137", walletClientType: name, connectorType: "injected" } as any;
    const { message } = await p.auth.siwe.init(wallet, location.host, location.origin);
    const signature = await createWalletClient({ account: address as `0x${string}`, chain: polygon, transport: custom(provider) }).signMessage({ message });
    await p.auth.siwe.loginWithSiwe(signature, wallet, message);
  } catch (e) { throw say((e as any)?.code === 4001 || /reject|denied/i.test(String((e as Error).message)) ? "You cancelled in your wallet. Nothing was changed." : "That wallet couldn’t connect. Unlock it and try again.", e); }
  return open(p, provider, address, true);
}

/** An account Polymarket already knows keeps its wallet; anyone else gets a new one. */
async function known(address: string): Promise<string | undefined> {
  try {
    const found = await json(`https://gamma-api.polymarket.com/public-profile?address=${address}`);
    return /^0x[0-9a-fA-F]{40}$/.test(found.proxyWallet ?? "") ? found.proxyWallet : undefined;
  } catch (e) {
    if ((e as Error).message === "404") return undefined;
    // Guessing here could open an empty wallet beside the one with the money in it.
    throw say("Polymarket didn’t answer, so your account couldn’t be opened. Try again in a moment.", e);
  }
}

export async function open(p: Pick<Privy, "getAccessToken" | "auth">, provider: EIP1193Provider, address: string, asks: boolean): Promise<Session> {
  const signer = signerFrom(createWalletClient({ account: getAddress(address), chain: polygon, transport: custom(provider) }));
  const environment = forkEnvironmentConfig({ name: "pulse-web", rpc: "https://polygon-bor-rpc.publicnode.com", relayer: { rest: RELAY } }, production);
  const wallet = await known(address);
  let client: Awaited<ReturnType<typeof createSecureClient>>;
  try {
    client = await createSecureClient({
      signer, environment, ...(wallet && { wallet }),
      // Pulse's sign-in goes to Pulse's relay and nowhere else: `isBuilderKey`
      // false keeps it out of every request to Polymarket.
      apiKey: {
        isBuilderKey: false, supportGasless: true,
        authorize: async () => {
          const token = await p.getAccessToken();
          if (!token) throw say("Sign in again to carry on.");
          return { Authorization: `Bearer ${token}` };
        },
      } as any,
    });
  } catch (e) { throw say(words(e, "Your account couldn’t be opened. Try again in a moment."), e); }
  remember(!asks);

  let approved = false;
  return {
    wallet: client.account.wallet.toLowerCase(),
    asks,
    async place(t) {
      try {
        // Once per account: lets Polymarket's exchange take the dollars and
        // shares an order names. Nothing is sent if it's already set.
        if (!approved) { await client.setupTradingApprovals(); approved = true; }
      } catch (e) { throw say(words(e, "Your account couldn’t be set up for trading. No order was sent."), e); }
      const common = { assetId: t.token, builderCode: BUILDER }, side = t.act === "buy" ? OrderSide.BUY : OrderSide.SELL;
      let out: Awaited<ReturnType<typeof client.placeLimitOrder>>;
      try {
        out = t.kind === "limit" ? await client.placeLimitOrder({ ...common, side, price: t.price, size: t.shares })
          : t.act === "buy" ? await client.placeMarketOrder({ ...common, side: OrderSide.BUY, amount: t.cash, maxPrice: t.price })
          : await client.placeMarketOrder({ ...common, side: OrderSide.SELL, shares: t.shares, minPrice: t.price });
      } catch (e) { throw say(words(e, "We didn’t hear back. Your order may have gone through, so check your portfolio before trying again."), e); }
      if (!out.ok) throw say(refusal(out.code, out.message));
      const made = Number(out.makingAmount), took = Number(out.takingAmount);
      const [shares, cash] = t.act === "buy" ? [took, made] : [made, took];
      if (!shares && t.kind === "market" && String(out.status) !== "delayed") throw say("The price moved before your order arrived. Nothing was traded.");
      return { shares, cash, resting: !shares };
    },
    async orders() {
      const rows: Waiting[] = [];
      for await (const page of client.listOpenOrders()) {
        for (const o of page.items) rows.push({ id: o.id, act: o.side.toUpperCase() === "SELL" ? "sell" : "buy", outcome: o.outcome, price: Number(o.price), size: Number(o.originalSize), filled: Number(o.sizeMatched) });
        if (rows.length >= 500) break;
      }
      return rows;
    },
    async cancel(id) {
      const { canceled } = await client.cancelOrder({ orderId: id });
      if (!canceled.some((c) => String(c) === id)) throw new Error("not cancelled");
    },
    async signOut() {
      remember(false);
      await p.auth.logout();
    },
  };
}

/** What went wrong, when it's something a person can do something about. */
function words(e: unknown, otherwise: string): string {
  const chain: any[] = [];
  for (let x: any = e; x && chain.length < 6; x = x.cause) chain.push(x);
  const names = chain.map((x) => String(x.name)), text = chain.map((x) => String(x.message)).join(" ");
  if (names.includes("CancelledSigningError") || chain.some((x) => x.code === 4001)) return "You cancelled. Nothing was sent.";
  if (names.includes("InsufficientLiquidityError")) return "The price moved. Check the new one and try again.";
  if (names.includes("RateLimitError")) return "Polymarket is busy. Nothing was sent, so try again in a moment.";
  if (names.includes("RequestRejectedError")) return refusal("", text);
  if (names.includes("UserInputError") || names.includes("SigningError")) return "That order couldn’t be made, so nothing was sent. Check the amount and try again.";
  return otherwise;
}
function refusal(code: string, message: string): string {
  const text = `${code} ${message}`;
  if (/balance|allowance/i.test(text)) return "There isn’t enough in your account for this order and its fees.";
  if (/region|geoblock|restricted/i.test(text)) return "Polymarket doesn’t take orders from where you are.";
  if (/no orders found|not.?match|fully filled|FOK|FAK/i.test(text)) return "The price moved before your order arrived. Nothing was traded.";
  if (/min|size|tick/i.test(text)) return "Polymarket needs a larger order at this price.";
  if (/closed|not accepting|not.?ready|paused|cancel.?only/i.test(text)) return "This market isn’t taking orders right now.";
  return "Polymarket refused this order. Nothing was traded.";
}
