export const CONTACT = "support@pulseswipe.online";
export const SITE = "https://www.pulseswipe.online";

/** The App Store page. Set it at launch: every button follows. */
export const APP_STORE = "";

/** The header on every page. */
export const sections = [
  ["/#markets", "Markets"], ["/#games", "Games"], ["/#fees", "Fees"], ["/#security", "Security"], ["/#questions", "Questions"],
] as const;

/** The footer, and the list beside every information page. */
export const groups = [
  { name: "Help", links: [["/support", "Support"], ["/delete-account", "Delete your account"], ["/security", "Security"]] },
  { name: "Trading", links: [["/risk", "Risks"], ["/fees", "Fees"], ["/regions", "Where you can trade"]] },
  { name: "Legal", links: [["/terms", "Terms of Use"], ["/privacy", "Privacy Policy"], ["/licences", "Licences"]] },
] as const;
