import type { Metadata } from "next";
import { HomePage } from "@/components/HomePage";

const SHARE_TITLE = "A friend shared Pocket with you";
const SHARE_DESCRIPTION = "See what’s left before you spend. Free, open source, offline-first, and no bank login required.";

// The link in Pocket's share sheet. It renders the homepage with peer-endorsement framing under its
// own path so shared visits can be counted (analytics drop query strings). Search engines skip it
// and treat / as the canonical page.
export const metadata: Metadata = {
  title: `${SHARE_TITLE} · Pocket for Mac`,
  description: SHARE_DESCRIPTION,
  alternates: { canonical: "/" },
  robots: { index: false, follow: true },
  openGraph: {
    type: "website",
    url: "/share/",
    siteName: "PocketLeft",
    title: SHARE_TITLE,
    description: SHARE_DESCRIPTION,
    images: [{ url: "/screenshot-overview.png", width: 1600, height: 1283, alt: "Pocket for Mac showing your balance, forecast, and subscriptions" }],
  },
  twitter: {
    card: "summary_large_image",
    title: SHARE_TITLE,
    description: SHARE_DESCRIPTION,
    images: ["/screenshot-overview.png"],
  },
};

export default function SharePage() {
  return <HomePage locale="en" shared />;
}
