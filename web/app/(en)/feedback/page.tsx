import { FeedbackPage, feedbackMetadata } from "@/components/FeedbackPage";

export const metadata = feedbackMetadata("en");

export default function Feedback() {
  return <FeedbackPage locale="en" />;
}
