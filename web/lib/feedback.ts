import type { Locale } from "./locale";

/** The feedback API and dashboard shared by all of Orlando's products. It allows 10 messages a minute per visitor. */
export const FEEDBACK_API = "https://www.orlandoascanio.com/api/products/feedback";

export const KINDS = ["bug", "idea", "other"] as const;
export const APPS = ["mac", "windows", "phone", "web", "website"] as const;
export const MESSAGE_LIMIT = 4000; // the API stops at 5000

export type Kind = (typeof KINDS)[number];
export type App = (typeof APPS)[number];

export type Feedback = {
  kind: Kind;
  message: string;
  email: string;
  app: App | null;
  version: string | null;
  system: string | null;
  locale: Locale;
};

const oneOf = <T extends string>(list: readonly T[], value: string | null) => list.find((item) => item === value) ?? null;

/** A version or system name from an app's link, such as "1.8.8" or "macOS 26.1". Anything else is dropped. */
const detail = (value: string | null) => (value && /^[\w .-]{1,40}$/.test(value) ? value : null);

/** What an app's link says about where the visitor came from: /feedback/?app=mac&version=1.8.8&system=macOS+26.1 */
export function readSource(search: string) {
  const params = new URLSearchParams(search);
  return {
    kind: oneOf(KINDS, params.get("kind")),
    app: oneOf(APPS, params.get("app")),
    version: detail(params.get("version")),
    system: detail(params.get("system")),
  };
}

/** The request the API expects, or the field to fix first. */
export function toRequest({ kind, message, email, app, version, system, locale }: Feedback) {
  // Postgres text can't hold a null character.
  const note = message.replaceAll("\0", "").trim();
  if (!note || note.length > MESSAGE_LIMIT) return { error: "message" as const };
  const user_email = email.trim();
  if (user_email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(user_email)) return { error: "email" as const };
  return {
    body: {
      app_id: "pocket",
      note,
      ...(user_email && { user_email }),
      metadata: {
        type: kind,
        ...(app && { app }),
        ...(version && { version }),
        ...(system && { system }),
        locale,
      },
    },
  };
}
