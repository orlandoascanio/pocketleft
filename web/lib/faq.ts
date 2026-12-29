export type FaqItem = { q: string; a: string; link?: { href: string; label: string } };

// Shared by the homepage, its FAQPage schema, and /llms-full.txt.
export const FAQ: FaqItem[] = [
  {
    q: "What starting balance should I enter?",
    a: "Use today’s balance for the account or cash you want to track. Then record purchases and income from that point forward. Older transactions are already included in your starting amount.",
  },
  {
    q: "What if my Pocket balance differs from my bank’s?",
    a: "Compare recent entries in History with your bank transactions. Add a missing purchase, correct an amount, or remove a duplicate.",
    link: { href: "/guides/manual-vs-bank-sync/", label: "Read the manual tracking guide" },
  },
  {
    q: "Can I use Pocket on my phone?",
    a: "Yes. Set up your own Supabase project, then pair your phone to open the same ledger in the Pocket web app.",
    link: { href: "/guides/self-hosting/", label: "See the pairing steps" },
  },
  {
    q: "Which currencies does it support?",
    a: "Any standard currency. If you move to another country, switch in Settings: Pocket converts your balance at today’s rate, which you can edit, and what you already paid stays in the currency you paid it in. Pocket for Windows changes only the label for now.",
  },
  {
    q: "How do I move Pocket to a new Mac?",
    a: "Export your data from Settings on the old Mac, then import that file on the new one.",
    link: { href: "/guides/back-up-your-data/", label: "Read the backup and move guide" },
  },
];

export const FAQ_ES: FaqItem[] = [
  {
    q: "¿Qué saldo inicial debo ingresar?",
    a: "Usa el saldo de hoy de la cuenta o el efectivo que quieras controlar. A partir de ahí, registra tus compras e ingresos. Los movimientos anteriores ya están incluidos en el saldo inicial.",
  },
  {
    q: "¿Qué hago si el saldo de Pocket no coincide con el de mi banco?",
    a: "Compara los movimientos recientes del historial con los de tu banco. Agrega la compra que falte, corrige el monto o elimina un duplicado.",
    link: { href: "/guides/manual-vs-bank-sync/", label: "Lee la guía de registro manual (en inglés)" },
  },
  {
    q: "¿Puedo usar Pocket en mi celular?",
    a: "Sí. Configura tu propio proyecto de Supabase y luego vincula el celular para abrir el mismo registro en la app web de Pocket.",
    link: { href: "/guides/self-hosting/", label: "Mira los pasos para vincularlo (en inglés)" },
  },
  {
    q: "¿Qué monedas admite?",
    a: "Cualquier moneda estándar. Si te mudas a otro país, cámbiala en Settings: Pocket convierte tu saldo al tipo de cambio del día, que puedes corregir, y lo que ya pagaste se queda en la moneda en que lo pagaste. Por ahora, Pocket para Windows solo cambia el símbolo.",
  },
  {
    q: "¿Cómo transfiero mis datos de Pocket a otra Mac?",
    a: "Exporta tus datos desde la configuración de Pocket en la Mac anterior e importa ese archivo en la nueva.",
    link: { href: "/guides/back-up-your-data/", label: "Lee la guía de copias de seguridad (en inglés)" },
  },
];
