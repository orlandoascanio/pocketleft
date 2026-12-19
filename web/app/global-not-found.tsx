import type { Metadata } from "next";
import { SiteDocument } from "@/components/SiteDocument";
import { SiteFooter } from "@/components/SiteFooter";
import { DownloadIcon, SiteNav } from "@/components/SiteNav";
import { HOMEPAGE_PATHS } from "@/lib/locale";
import { DOWNLOAD_PAGE, SITE_URL } from "@/lib/site";
import "./(en)/guides/guides.css";

export const metadata: Metadata = {
  metadataBase: new URL(SITE_URL),
  title: "Page not found · Pocket for Mac",
  icons: { icon: "/icon.svg", apple: "/apple-touch-icon.png" },
  robots: { index: false },
};

export { viewport } from "@/lib/site-viewport";

export default function GlobalNotFound() {
  return <SiteDocument locale="en">
    <SiteNav />
    <main className="wrap guides-index">
      <header className="guides-intro">
        <div>
          <h1>This page isn’t here</h1>
          <p className="guide-lead">The link may be old or mistyped. You can still download Pocket, read a guide, or start from the homepage.</p>
          <div className="cta" style={{ justifyContent: "flex-start" }}>
            <a className="pill pill-dark" href={DOWNLOAD_PAGE}><DownloadIcon />Download options</a>
            <a className="pill pill-soft" href="/guides/">Browse guides</a>
          </div>
          <p className="guide-lead" lang="es"><a href={HOMEPAGE_PATHS.es}>Ir al inicio en español</a></p>
        </div>
        <img src="/pocket-sculpture.webp" alt="" width={260} height={260} />
      </header>
    </main>
    <SiteFooter />
  </SiteDocument>;
}
