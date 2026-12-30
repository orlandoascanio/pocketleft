import type { Metadata } from "next";
import { FeedbackForm } from "@/components/FeedbackForm";
import { SiteFooter } from "@/components/SiteFooter";
import { SiteNav } from "@/components/SiteNav";
import { FEEDBACK_PATHS, alternateLanguages, type Locale } from "@/lib/locale";
import { ISSUES_URL } from "@/lib/site";
import "@/app/feedback.css";

const pageCopy = {
  en: {
    title: "Send feedback · Pocket",
    description: "Report a bug or suggest an idea for Pocket. No account needed.",
    heading: "Send feedback",
    lead: "Report a bug, suggest an idea, or ask a question. You don’t need an account.",
    github: "Prefer GitHub?",
    issue: "Open an issue",
    public: "Issues there are public.",
  },
  es: {
    title: "Enviar comentarios · Pocket",
    description: "Reporta un problema o sugiere una idea para Pocket. No necesitas una cuenta.",
    heading: "Enviar comentarios",
    lead: "Reporta un problema, sugiere una idea o haz una pregunta. No necesitas una cuenta.",
    github: "¿Prefieres GitHub?",
    issue: "Abre un issue",
    public: "Allí los mensajes son públicos.",
  },
};

export function feedbackMetadata(locale: Locale): Metadata {
  const { title, description } = pageCopy[locale];
  const url = FEEDBACK_PATHS[locale];
  return {
    title,
    description,
    alternates: { canonical: url, languages: alternateLanguages(FEEDBACK_PATHS) },
    openGraph: { type: "website", siteName: "PocketLeft", locale, title, description, url },
  };
}

export function FeedbackPage({ locale }: { locale: Locale }) {
  const copy = pageCopy[locale];
  return (
    <>
      <SiteNav locale={locale} />
      <main className="feedback wrap">
        <h1>{copy.heading}</h1>
        <p className="feedback-lead">{copy.lead}</p>
        <FeedbackForm locale={locale} />
        <p className="feedback-note">{copy.github} <a href={ISSUES_URL}>{copy.issue}</a>. {copy.public}</p>
      </main>
      <SiteFooter locale={locale} />
    </>
  );
}
