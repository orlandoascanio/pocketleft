import { ButtonFx } from "@/components/ButtonFx";
import { DownloadDialog } from "@/components/DownloadDialog";
import { Faq } from "@/components/Faq";
import { DownloadIcon, SiteNav } from "@/components/SiteNav";
import { Tour } from "@/components/Tour";
import { HeroAnnounce } from "@/components/HeroAnnounce";
import { QuickEntryPreview } from "@/components/QuickEntryPreview";
import { RenewalPreview } from "@/components/RenewalPreview";
import { HeroScene } from "@/components/HeroScene";
import { ForDesktopPlatform, HeroActions, HeroDownloadDetails, HeroPlatformHeadline } from "@/components/PlatformDownload";
import { SiteFooter } from "@/components/SiteFooter";
import { FAQ, FAQ_ES } from "@/lib/faq";
import { HOME_COPY } from "@/lib/home-copy";
import { DOWNLOAD_PATHS, HOMEPAGE_PATHS, SPANISH_DESCRIPTION, type Locale } from "@/lib/locale";
import { ALTERNATE_NAMES, AUTHOR, DISAMBIGUATION, PROFILES, PUBLISHER, schemaGraph } from "@/lib/schema";
import "@/app/home.css";
import { RELEASES, releaseId } from "@/lib/releases";
import {
  DESCRIPTION,
  DOWNLOAD_URL,
  SELF_HOSTING_GUIDE_URL,
  SITE_URL,
  VERSION,
} from "@/lib/site";

const englishJsonLd = [
  {
    "@context": "https://schema.org",
    "@type": "WebSite",
    name: "PocketLeft",
    alternateName: ["Pocket for Mac", "pocketleft.app"],
    url: `${SITE_URL}/`,
  },
  {
    "@context": "https://schema.org",
    "@type": "SoftwareApplication",
    "@id": `${SITE_URL}/#software`,
    name: "Pocket for Mac",
    alternateName: ALTERNATE_NAMES,
    description: DESCRIPTION,
    disambiguatingDescription: DISAMBIGUATION,
    url: `${SITE_URL}/`,
    downloadUrl: DOWNLOAD_URL,
    softwareVersion: VERSION,
    image: `${SITE_URL}/screenshot-overview.png`,
    datePublished: RELEASES[RELEASES.length - 1].date,
    dateModified: RELEASES[0].date,
    releaseNotes: `${SITE_URL}/changelog/#mac`,
    author: AUTHOR,
    publisher: PUBLISHER,
    sameAs: PROFILES,
    featureList: [
      "Recorded balance in the Mac menu bar",
      "Manual spending and income entries with categories",
      "Quick-add buttons with Command-1 through Command-9",
      "Undo the last quick entry from its confirmation",
      "Hide the balance in the menu bar and Quick Entry",
      "Weekly, every-two-weeks, monthly, quarterly and yearly repeating payments",
      "Subscription renewal countdowns and custom macOS reminders",
      "Subscription costs compared by month or year, with a preview of the savings from dropping one",
      "Expected payments that wait for confirmation",
      "Balance forecast for the next 1, 3, 6 or 12 months, including usual everyday spending",
      "See what’s left until your next paycheck, after the bills due first",
      "Enter a price to find out if you can afford it before saving anything",
      "Import a CSV or PDF bank or card statement with duplicate checks and one-step undo",
      "History search and filters by name, category, amount and date",
      "Local data file with seven daily backups, JSON export/import, CSV export, and CSV and PDF statement import",
      "One-click updates that download, check and install inside the app",
      "Optional self-hosted sync with a Pocket web app for phones that opens straight to a new entry",
    ],
    operatingSystem: "macOS 14 or later",
    applicationCategory: "FinanceApplication",
    offers: { "@type": "Offer", price: "0", priceCurrency: "USD" },
    isAccessibleForFree: true,
    screenshot: [`${SITE_URL}/screenshot-overview.png`, `${SITE_URL}/screenshot-plan.png`],
  },
];

export function HomePage({ locale, shared = false }: { locale: Locale; shared?: boolean }) {
  const copy = HOME_COPY[locale];
  const spanish = locale === "es";
  const downloadPage = DOWNLOAD_PATHS[locale];
  const faq = spanish ? FAQ_ES : FAQ;
  const url = SITE_URL + HOMEPAGE_PATHS[locale];
  const [website, software] = englishJsonLd;
  const jsonLd = [
    { ...website, url, inLanguage: locale },
    spanish ? {
      ...software,
      description: SPANISH_DESCRIPTION,
      url,
      disambiguatingDescription: undefined,
      featureList: undefined,
    } : software,
    {
      "@context": "https://schema.org",
      "@type": "FAQPage",
      inLanguage: locale,
      mainEntity: faq.map(({ q, a }) => ({ "@type": "Question", name: q, acceptedAnswer: { "@type": "Answer", text: a } })),
    },
  ];

  return (
    <>
      <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: JSON.stringify(schemaGraph(jsonLd)) }} />
      <SiteNav locale={locale} />

      <main className="home">
        <section className="hero hero-dimensional wrap">
          <div className="hero-copy">
            {shared && (
              <p className="share-endorsement" role="note">
                <span className="share-endorsement-dot" aria-hidden="true" />
                {spanish
                  ? "Alguien te recomendó Pocket — gratis, sin conexión y sin vincular tu banco."
                  : "A friend shared Pocket with you — free, offline-first, no bank login."}
              </p>
            )}
            <HeroAnnounce>
              <a className="announce" href={"/changelog/#" + releaseId(VERSION)}>
                <span className="announce-tag">{copy.newRelease}</span>
                <b>Pocket {VERSION.replace(/\.0$/, "")}</b>
                <span className="announce-text">{copy.releaseSummary}</span>
                <span className="announce-arrow" aria-hidden="true">
                  ↗
                </span>
              </a>
            </HeroAnnounce>
            <HeroPlatformHeadline locale={locale} />
            <HeroActions locale={locale} downloadIcon={<DownloadIcon />} />
          </div>
          <HeroScene locale={locale} />
          <div className="hero-details"><HeroDownloadDetails locale={locale} /></div>
        </section>

        <section className="wrap home-section" id="tour">
          <div className="home-split">
            <div className="story-copy" id="waiting">
              <h2>{copy.tourHeading}</h2>
              <p>{copy.tourIntro}</p>
              <p>{copy.incomeAction}</p>
              <a className="feature-guide" href="/guides/expected-income/">{copy.incomeGuide} <span aria-hidden="true">→</span></a>
            </div>
            <figure className="pocket-film" id="video">
              <video controls playsInline preload="none" width={1920} height={1080}
                poster="/media/pocket-for-mac-demo.webp" aria-label={copy.videoLabel}>
                <source src="/media/pocket-for-mac-demo.mp4" type="video/mp4" />
                <a href="/media/pocket-for-mac-demo.mp4">{copy.videoLink}</a>
              </video>
            </figure>
          </div>
          <div className="tour-gallery">
            <h3>{copy.tourGallery}</h3>
            <Tour initialView="overview" locale={locale} />
          </div>
        </section>

        {/* Looking back: record a purchase, then see where the month went. */}
        <div className="wrap home-section home-pair">
          <section id="quick-add">
            <div className="story-copy">
              <h2>{copy.quickHeading}</h2>
              <p>{copy.quickIntro}</p>
              <p>{copy.quickDetails}</p>
              <a className="feature-guide" href="/guides/quick-add-spending/">{copy.quickGuide} <span aria-hidden="true">→</span></a>
            </div>
            <QuickEntryPreview locale={locale} />
          </section>
          <section id="categories">
            <div className="story-copy">
              <h2>{copy.categoriesHeading}</h2>
              <p>{copy.categoriesIntro}</p>
              <p>{copy.categoriesAction}</p>
            </div>
            <figure className="pocket-film" id="categories-video">
              <video controls muted playsInline preload="none" width={1660} height={1080}
                poster="/media/categories-demo.webp" aria-label={copy.categoriesVideoLabel}>
                <source src="/media/categories-demo.mp4" type="video/mp4" />
                <a href="/media/categories-demo.mp4">{copy.categoriesVideoLink}</a>
              </video>
            </figure>
          </section>
        </div>

        {/* Looking ahead: the balance before payday, then what renews. */}
        <section className="wrap home-section home-split" id="plan">
          <div className="story-copy">
            <h2>{copy.planHeading}</h2>
            <p>{copy.planIntro}</p>
            <p>{copy.planDetails}</p>
            <a className="feature-guide" href="/guides/freelance-income/#before-payday">{copy.planGuide} <span aria-hidden="true">→</span></a>
          </div>
          <picture className="story-screen">
            <source media="(prefers-color-scheme: dark)" srcSet="/media/plan-detail-1-8-5-dark.webp" />
            <img src="/media/plan-detail-1-8-5-light.webp" width={1656} height={1470} loading="lazy" alt={copy.planImage} />
          </picture>
        </section>

        <section className="home-section home-band" id="subscriptions">
          <div className="wrap">
            <div className="home-head">
              <h2>{copy.renewalHeading}</h2>
              <div className="story-copy">
                <p>{copy.renewalDetails}</p>
                <a className="feature-guide" href="/guides/track-subscriptions/">{copy.renewalGuide} <span aria-hidden="true">→</span></a>
              </div>
            </div>
            <figure className="pocket-film" id="subscriptions-video">
              <video controls muted playsInline preload="none" width={1660} height={1080}
                poster="/media/subscriptions-demo.webp" aria-label={copy.renewalVideoLabel}>
                <source src="/media/subscriptions-demo.mp4" type="video/mp4" />
                <a href="/media/subscriptions-demo.mp4">{copy.renewalVideoLink}</a>
              </video>
            </figure>
            <div className="home-split">
              <div className="story-copy">
                <h3>{copy.renewalWindowHeading}</h3>
                <p>{copy.renewalIntro}</p>
              </div>
              <RenewalPreview locale={locale} />
            </div>
          </div>
        </section>

        <section className="wrap home-section home-pair home-help" aria-label={copy.helpLabel}>
          <div className="story-copy" id="private">
            <h2>{copy.privacyHeading}</h2>
            <p>{copy.privacyBody}</p>
            <a className="feature-guide" href={SELF_HOSTING_GUIDE_URL}>{copy.pairingGuide} <span aria-hidden="true">→</span></a>
          </div>
          <div className="story-copy" id="guides">
            <h2>{copy.helpHeading}</h2>
            <p>{copy.helpBody}</p>
            <div className="home-links">
              <a className="feature-guide" href="/guides/getting-started/">{copy.startGuide} <span aria-hidden="true">→</span></a>
              <a className="feature-guide" href="/guides/">{copy.allGuides} <span aria-hidden="true">→</span></a>
            </div>
          </div>
        </section>

        <section className="wrap home-section home-faq" id="faq" aria-labelledby="faq-heading">
          <h2 id="faq-heading">{copy.faqHeading}</h2>
          <Faq items={faq} />
        </section>

        <section className="wrap home-section home-platforms" id="downloads" aria-labelledby="downloads-heading">
          <div className="download-invitation">
            <div>
              <h2 id="downloads-heading">{copy.downloadHeading}</h2>
              <p>{copy.downloadBody}</p>
              <div className="home-platform-links">
                <a className="pill pill-dark" href={downloadPage}><DownloadIcon />{copy.downloadChoose}</a>
                <a className="feature-guide" id="windows" href={downloadPage + "#windows"}>{copy.windowsSetup}</a>
              </div>
            </div>
            <img src="/pocket-sculpture.webp" width={180} height={180} loading="lazy" alt="" />
          </div>
        </section>
      </main>

      <SiteFooter locale={locale} />

      <ForDesktopPlatform platform="mac"><DownloadDialog locale={locale} /></ForDesktopPlatform>
      <ButtonFx />
    </>
  );
}
