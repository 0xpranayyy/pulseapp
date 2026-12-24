export const CONTACT = "support@pulseswipe.online";
export const SITE = "https://pulse-markets-e2l.pages.dev";

/** The footer, and the list beside every information page. */
export const groups = [
  { name: "Help", links: [["/support", "Support"], ["/delete-account", "Delete your account"], ["/security", "Security"]] },
  { name: "Trading", links: [["/risk", "Risks"], ["/fees", "Fees"], ["/regions", "Where you can trade"]] },
  { name: "Legal", links: [["/terms", "Terms of Use"], ["/privacy", "Privacy Policy"], ["/licences", "Licences"]] },
] as const;
