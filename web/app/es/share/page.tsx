import type { Metadata } from "next";
import { HomePage } from "@/components/HomePage";
import { HOMEPAGE_PATHS } from "@/lib/locale";

const SHARE_TITLE = "Alguien te recomendó Pocket";
const SHARE_DESCRIPTION = "Mira cuánto dinero te queda antes de gastar. Gratis, sin conexión y sin vincular tu banco.";

// Enlace compartido desde Pocket en español. Muestra la portada con un aviso de recomendación y
// permite medir visitas compartidas sin usar parámetros de consulta.
export const metadata: Metadata = {
  title: `${SHARE_TITLE} · Pocket para Mac y Windows`,
  description: SHARE_DESCRIPTION,
  alternates: { canonical: HOMEPAGE_PATHS.es },
  robots: { index: false, follow: true },
  openGraph: {
    type: "website",
    locale: "es",
    url: "/es/share/",
    siteName: "PocketLeft",
    title: SHARE_TITLE,
    description: SHARE_DESCRIPTION,
    images: [{ url: "/screenshot-overview.png", width: 1600, height: 1283, alt: "Ventana principal de Pocket en una Mac" }],
  },
  twitter: {
    card: "summary_large_image",
    title: SHARE_TITLE,
    description: SHARE_DESCRIPTION,
    images: ["/screenshot-overview.png"],
  },
};

export default function SpanishSharePage() {
  return <HomePage locale="es" shared />;
}
