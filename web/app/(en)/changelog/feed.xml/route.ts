import { RELEASES, WINDOWS_RELEASES, releaseId, type Release } from "@/lib/releases";
import { SITE_URL } from "@/lib/site";

// An Atom feed of the changelog, so people can follow new releases in a feed reader.
export const dynamic = "force-static";

const escape = (text: string) =>
  text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const absolute = (url: string) => (url.startsWith("/") ? SITE_URL + url : url);

function entry(release: Release, platform: "Mac" | "Windows") {
  const url = `${SITE_URL}/changelog/#${platform === "Windows" ? "windows-" : ""}${releaseId(release.version)}`;
  const name = platform === "Mac" ? `Pocket for Mac ${release.version}` : `Pocket for Windows ${release.version} preview`;
  const links = [...(release.guideLinks ?? []), { title: "Release on GitHub", url: release.source }];
  const html = [
    `<p>${escape(release.summary)}</p>`,
    `<ul>${release.highlights.map((h) => `<li><strong>${escape(h.title)}.</strong> ${escape(h.description)}</li>`).join("")}</ul>`,
    `<p>${escape(release.detailsTitle)}</p>`,
    `<ul>${release.details.map((d) => `<li>${escape(d)}</li>`).join("")}</ul>`,
    `<p>${links.map((l) => `<a href="${escape(absolute(l.url))}">${escape(l.title)}</a>`).join(" · ")}</p>`,
  ].join("");
  return `  <entry>
    <id>${url}</id>
    <title>${escape(`${name}: ${release.title}`)}</title>
    <link rel="alternate" type="text/html" href="${url}"/>
    <updated>${release.date}T12:00:00Z</updated>
    <summary>${escape(release.summary)}</summary>
    <content type="html">${escape(html)}</content>
  </entry>`;
}

export function GET() {
  const entries = [
    ...RELEASES.map((release) => ({ release, platform: "Mac" as const })),
    ...WINDOWS_RELEASES.map((release) => ({ release, platform: "Windows" as const })),
  ].sort((a, b) => b.release.date.localeCompare(a.release.date));
  const xml = `<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <id>${SITE_URL}/changelog/</id>
  <title>What’s new in Pocket</title>
  <subtitle>Release notes for Pocket for Mac and the Windows preview.</subtitle>
  <link rel="alternate" type="text/html" href="${SITE_URL}/changelog/"/>
  <link rel="self" type="application/atom+xml" href="${SITE_URL}/changelog/feed.xml"/>
  <icon>${SITE_URL}/apple-touch-icon.png</icon>
  <author><name>Orlando Ascanio</name><uri>https://www.orlandoascanio.com</uri></author>
  <updated>${entries[0].release.date}T12:00:00Z</updated>
${entries.map(({ release, platform }) => entry(release, platform)).join("\n")}
</feed>
`;
  return new Response(xml, { headers: { "Content-Type": "application/atom+xml; charset=utf-8" } });
}
