"use client";

import { useEffect, useRef, useState, type FormEvent } from "react";
import { APPS, FEEDBACK_API, KINDS, MESSAGE_LIMIT, readSource, toRequest, type App, type Kind } from "@/lib/feedback";
import type { Locale } from "@/lib/locale";

const formCopy = {
  en: {
    kind: "What’s this about?",
    kinds: { bug: "A bug", idea: "An idea", other: "Something else" },
    message: { bug: "What happened?", idea: "What would help?", other: "Your message" },
    hint: {
      bug: "Include what you did and what you expected instead.",
      idea: "Tell us what you’re trying to do, too.",
      other: "",
    },
    privacy: "Leave out balances, account numbers and pairing codes.",
    app: "Which Pocket?",
    noApp: "Choose one (optional)",
    apps: { mac: "Mac app", windows: "Windows app", phone: "Phone app", web: "Web app", website: "This website" },
    include: "Also send",
    version: "version",
    email: "Email (optional)",
    emailHint: "Only used to reply to you.",
    send: "Send feedback",
    sending: "Sending…",
    privacyLink: "How feedback is handled",
    sent: "Thanks, your feedback was sent.",
    another: "Send another",
    errors: {
      message: `Write a message of up to ${MESSAGE_LIMIT.toLocaleString("en")} characters.`,
      email: "Check the email address, or leave it empty.",
      limit: "Too many messages were sent recently. Your message is still here, so try again in a minute.",
      failed: "We couldn’t confirm your feedback was sent. Your message is still here, so try again in a moment.",
    },
  },
  es: {
    kind: "¿De qué se trata?",
    kinds: { bug: "Un problema", idea: "Una idea", other: "Otra cosa" },
    message: { bug: "¿Qué pasó?", idea: "¿Qué te ayudaría?", other: "Tu mensaje" },
    hint: {
      bug: "Incluye qué hiciste y qué esperabas que pasara.",
      idea: "Cuéntanos también qué intentas hacer.",
      other: "",
    },
    privacy: "No incluyas saldos, números de cuenta ni códigos de vinculación.",
    app: "¿Qué versión de Pocket?",
    noApp: "Elige una (opcional)",
    apps: { mac: "App para Mac", windows: "App para Windows", phone: "App para celular", web: "App web", website: "Este sitio" },
    include: "Enviar también",
    version: "versión",
    email: "Correo electrónico (opcional)",
    emailHint: "Solo se usa para responderte.",
    send: "Enviar comentarios",
    sending: "Enviando…",
    privacyLink: "Cómo se manejan los comentarios (en inglés)",
    sent: "Gracias, recibimos tus comentarios.",
    another: "Enviar otro",
    errors: {
      message: `Escribe un mensaje de hasta ${MESSAGE_LIMIT.toLocaleString("en")} caracteres.`,
      email: "Revisa el correo electrónico o déjalo vacío.",
      limit: "Se enviaron demasiados mensajes hace poco. Tu mensaje sigue aquí: inténtalo de nuevo en un minuto.",
      failed: "No pudimos confirmar el envío. Tu mensaje sigue aquí: inténtalo de nuevo en un momento.",
    },
  },
};

type Problem = keyof (typeof formCopy)["en"]["errors"];

export function FeedbackForm({ locale }: { locale: Locale }) {
  const copy = formCopy[locale];
  const [source, setSource] = useState<ReturnType<typeof readSource> | null>(null);
  const [kind, setKind] = useState<Kind>("bug");
  const [app, setApp] = useState<App | "">("");
  const [include, setInclude] = useState(true);
  const [message, setMessage] = useState("");
  const [email, setEmail] = useState("");
  const [status, setStatus] = useState<"editing" | "sending" | "sent">("editing");
  const [problem, setProblem] = useState<Problem | null>(null);
  const messageField = useRef<HTMLTextAreaElement>(null);
  const emailField = useRef<HTMLInputElement>(null);
  const thanks = useRef<HTMLHeadingElement>(null);

  // The page is static, so what the app's link says is read in the browser.
  useEffect(() => {
    const found = readSource(location.search);
    setSource(found);
    if (found.kind) setKind(found.kind);
    if (found.app) setApp(found.app);
  }, []);

  useEffect(() => {
    if (status === "sent") thanks.current?.focus();
  }, [status]);

  // The version belongs to the app the visitor came from, so it goes away if they pick another one.
  const details = source?.app && source.app === app
    ? [source.version && `${copy.version} ${source.version}`, source.system].filter(Boolean).join(", ")
    : "";

  async function send(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (status === "sending") return;
    const request = toRequest({
      kind, message, email, app: app || null, locale,
      version: details && include ? source?.version ?? null : null,
      system: details && include ? source?.system ?? null : null,
    });
    if (request.error) return fail(request.error);
    setProblem(null);
    setStatus("sending");
    try {
      const response = await fetch(FEEDBACK_API, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(request.body),
        signal: AbortSignal.timeout(15_000),
      });
      if (response.ok) setStatus("sent");
      else fail(response.status === 429 ? "limit" : "failed");
    } catch {
      fail("failed");
    }
  }

  function fail(found: Problem) {
    setStatus("editing");
    setProblem(found);
    if (found === "message") messageField.current?.focus();
    if (found === "email") emailField.current?.focus();
  }

  function another() {
    setMessage("");
    setProblem(null);
    setStatus("editing");
    requestAnimationFrame(() => messageField.current?.focus());
  }

  if (status === "sent") {
    return (
      <div className="feedback-card feedback-sent">
        <h2 ref={thanks} tabIndex={-1}>{copy.sent}</h2>
        <button className="pill pill-line" type="button" onClick={another}>{copy.another}</button>
      </div>
    );
  }

  return (
    <form className="feedback-card" method="post" noValidate onSubmit={send}>
      <fieldset>
        <legend>{copy.kind}</legend>
        <div className="feedback-kinds">
          {KINDS.map((value) => (
            <label key={value}>
              <input type="radio" name="kind" value={value} checked={kind === value} onChange={() => setKind(value)} />
              <span>{copy.kinds[value]}</span>
            </label>
          ))}
        </div>
      </fieldset>

      <div className="feedback-field">
        <label htmlFor="feedback-message">{copy.message[kind]}</label>
        <textarea
          id="feedback-message" name="message" ref={messageField} rows={6} required maxLength={MESSAGE_LIMIT}
          value={message} onChange={(e) => setMessage(e.target.value)}
          aria-invalid={problem === "message"} aria-describedby="feedback-message-hint feedback-problem"
        />
        <p id="feedback-message-hint" className="feedback-hint">{copy.hint[kind]} {copy.privacy}</p>
      </div>

      <div className="feedback-field">
        <label htmlFor="feedback-app">{copy.app}</label>
        <select id="feedback-app" name="app" value={app} onChange={(e) => setApp(e.target.value as App | "")}>
          <option value="">{copy.noApp}</option>
          {/* The phone app isn't in the stores yet, so only people who came from it see it. */}
          {APPS.filter((value) => value !== "phone" || source?.app === "phone").map((value) => (
            <option key={value} value={value}>{copy.apps[value]}</option>
          ))}
        </select>
        {details && (
          <label className="feedback-check">
            <input type="checkbox" checked={include} onChange={(e) => setInclude(e.target.checked)} />
            {copy.include} {details}
          </label>
        )}
      </div>

      <div className="feedback-field">
        <label htmlFor="feedback-email">{copy.email}</label>
        <input
          id="feedback-email" name="email" type="email" ref={emailField} autoComplete="email"
          value={email} onChange={(e) => setEmail(e.target.value)}
          aria-invalid={problem === "email"} aria-describedby="feedback-email-hint feedback-problem"
        />
        <p id="feedback-email-hint" className="feedback-hint">{copy.emailHint}</p>
      </div>

      <p id="feedback-problem" className="feedback-problem" role="alert">{problem && copy.errors[problem]}</p>
      <div className="feedback-actions">
        <button className="pill pill-dark" type="submit" aria-disabled={status === "sending"}>
          {status === "sending" ? copy.sending : copy.send}
        </button>
        <a href="/privacy/#feedback">{copy.privacyLink}</a>
      </div>
    </form>
  );
}
