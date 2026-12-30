import { FeedbackPage, feedbackMetadata } from "@/components/FeedbackPage";

export const metadata = feedbackMetadata("es");

export default function Feedback() {
  return <FeedbackPage locale="es" />;
}
