// Writes the logos Pocket shows for well-known subscriptions, for the web app and the Mac app at once.
// They ship inside the apps, so no service ever learns what someone subscribes to.
//
//   npm pack simple-icons@16.41.0 && mkdir simple-icons && tar xzf simple-icons-16.41.0.tgz -C simple-icons --strip-components=1
//   npm pack simple-icons@11.15.0 && mkdir simple-icons-11 && tar xzf simple-icons-11.15.0.tgz -C simple-icons-11 --strip-components=1
//   node web/scripts/build-brands.mjs simple-icons simple-icons-11
//
// The second package is only for ASK_FIRST: companies whose rules ask for permission to show their logo, which newer
// versions of Simple Icons left out for that reason. To drop them all, empty that list and run this again.
//
// Logos come from Simple Icons (CC0). They remain trademarks of their owners and only identify the service.
import { readFileSync, writeFileSync } from "node:fs";

const [source, older] = process.argv.slice(2);
if (!source || !older) throw new Error("Pass the folders of both unpacked simple-icons packages.");

// slug | names people type, longest match wins | options
// "exact": an everyday word too, so it only counts as the whole name (plan words like "Premium" aside).
// A service can have two lines, one of them exact.
// "bg/fg": the colors of the service's own app icon, where they aren't the logo on its brand color. A third is the color of its tile,
// when that isn't its brand color: Netflix takes the black of its icon, since so many other brands are red.
const ASK_FIRST = `
adobe | adobe, photoshop, lightroom, acrobat
adobecreativecloud | adobe creative cloud, creative cloud
openai | chatgpt, chat gpt, openai | FFFFFF/000000/000000
disneyplus | disney, disney plus | 0B1B4D/FFFFFF/113CCF
amazon | amazon, amazon prime, amazon music, prime video, kindle unlimited | FF9900/000000
amazon | prime | exact
microsoft | microsoft, microsoft 365, office 365, onedrive, copilot pro | 0078D4/FFFFFF/0078D4
xbox | xbox, game pass
canva | canva
slack | slack
`;
const BRANDS = `
netflix | netflix | 000000/E50914/000000
spotify | spotify
youtube | youtube, yt premium | FFFFFF/FF0000
youtubemusic | youtube music, yt music
icloud | icloud | FFFFFF/3693F3
apple | apple, apple one, apple care, applecare | exact
appletv | apple tv
applemusic | apple music
applearcade | apple arcade
applepodcasts | apple podcasts
hbomax | hbo max
hbomax | max | exact
hbo | hbo
paramountplus | paramount
crunchyroll | crunchyroll
mubi | mubi
fubo | fubo, fubotv
viaplay | viaplay
f1 | f1 tv, formula 1
nba | nba, nba league pass
plex | plex, plex pass | 000000/EBAF00
trakt | trakt
letterboxd | letterboxd
twitch | twitch
deezer | deezer
tidal | tidal | exact
soundcloud | soundcloud
pandora | pandora | exact
audible | audible | F8991C/FFFFFF
pocketcasts | pocket casts
overcast | overcast | exact
playstation | playstation, ps plus, psn
steam | steam | exact
ea | ea play, ea sports
ubisoft | ubisoft
epicgames | epic games
nvidia | nvidia, geforce now
discord | discord
roblox | roblox
claude | claude, claude code
anthropic | anthropic
perplexity | perplexity
googlegemini | google gemini, google ai pro, google ai ultra, gemini advanced | FFFFFF/4285F4
cursor | cursor | exact
windsurf | windsurf | exact
suno | suno
elevenlabs | elevenlabs, eleven labs
huggingface | hugging face, huggingface
github | github
gitlab | gitlab
replit | replit
vercel | vercel
netlify | netlify
cloudflare | cloudflare
digitalocean | digitalocean, digital ocean
render | render | exact
supabase | supabase
hetzner | hetzner
vultr | vultr
hostinger | hostinger
namecheap | namecheap
godaddy | godaddy
porkbun | porkbun
expo | expo | exact
jetbrains | jetbrains
sentry | sentry | exact
raycast | raycast
setapp | setapp
warp | warp | exact
figma | figma
framer | framer | exact
webflow | webflow
squarespace | squarespace
wix | wix
shopify | shopify
wordpress | wordpress
notion | notion | exact
obsidian | obsidian | exact
evernote | evernote
todoist | todoist
ticktick | ticktick
linear | linear | exact
zoom | zoom | exact
asana | asana
trello | trello
clickup | clickup
airtable | airtable
miro | miro | exact
loom | loom | exact
grammarly | grammarly
calendly | calendly
zapier | zapier
mailchimp | mailchimp
buffer | buffer | exact
hubspot | hubspot
intercom | intercom | exact
quickbooks | quickbooks
xero | xero
dropbox | dropbox
box | box | exact
mega | mega | exact
backblaze | backblaze
google | google, google one, google workspace | FFFFFF/4285F4
googledrive | google drive | FFFFFF/4285F4
gmail | gmail | FFFFFF/EA4335
1password | 1password, 1 password
bitwarden | bitwarden
lastpass | lastpass
dashlane | dashlane
nordvpn | nordvpn, nord vpn
expressvpn | expressvpn, express vpn
surfshark | surfshark
mullvad | mullvad
proton | proton, proton unlimited
protonvpn | proton vpn, protonvpn
protonmail | proton mail, protonmail
tailscale | tailscale
duolingo | duolingo, super duolingo | 58CC02/FFFFFF
headspace | headspace
strava | strava
peloton | peloton
fitbit | fitbit
coursera | coursera
udemy | udemy
skillshare | skillshare
codecademy | codecademy
datacamp | datacamp
chessdotcom | chess com
hellofresh | hellofresh, hello fresh
uber | uber, uber one | exact
ubereats | uber eats
doordash | doordash, dashpass
instacart | instacart
deliveroo | deliveroo
lyft | lyft
tinder | tinder
substack | substack
patreon | patreon
kofi | ko fi, kofi
reddit | reddit
telegram | telegram
x | x, x com, twitter | exact
newyorktimes | new york times, nyt, nytimes
verizon | verizon
vodafone | vodafone
movistar | movistar
o2 | o2 | exact
orange | orange | exact
`;
const parse = (list) => list.trim().split("\n").filter(Boolean).map((line) => line.split("|").map((part) => part.trim()));

const icons = JSON.parse(readFileSync(`${source}/data/simple-icons.json`, "utf8"));
const slugOf = (icon) => icon.slug ?? icon.title.toLowerCase().replaceAll("+", "plus").replaceAll(".", "dot").replaceAll("&", "and").normalize("NFD").replace(/[^a-z\d]/g, "");
const bySlug = new Map(icons.map((icon) => [slugOf(icon), icon]));
const olderIcons = JSON.parse(readFileSync(`${older}/_data/simple-icons.json`, "utf8"));
const olderBySlug = new Map((olderIcons.icons ?? olderIcons).map((icon) => [slugOf(icon), icon]));

const luminance = (hex) => {
  const [r, g, b] = [0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255).map((v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};
const mixWithWhite = (hex, part) => [0, 2, 4].map((i) => Math.round(parseInt(hex.slice(i, i + 2), 16) * (1 - part) + 255 * part).toString(16).padStart(2, "0")).join("").toUpperCase();

// macOS can't read arcs whose two flags run into the next number ("0 01.5" for "0 0 1 .5"), so give each its own space.
const spaceArcs = (path) => path.replace(/([aA])([^a-zA-Z]*)/g, (_, command, numbers) => {
  const out = [];
  let rest = numbers;
  while ((rest = rest.replace(/^[\s,]+/, ""))) {
    const flag = out.length % 7 === 3 || out.length % 7 === 4;
    const [value] = rest.match(flag ? /^[01]/ : /^[+-]?(\d+\.?\d*|\.\d+)(e[+-]?\d+)?/i);
    out.push(value);
    rest = rest.slice(value.length);
  }
  if (out.length % 7) throw new Error(`Can't read the arc "${numbers}"`);
  return command + out.join(" ");
});

// Which of Pocket's own subscription colors (blue, orange, purple, teal, pink, indigo, brown) this one could be mistaken for, or -1.
const HUES = [213, 29, 279, 189, 347, 241];
const lookalike = (hex) => {
  const [r, g, b] = [0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16)), max = Math.max(r, g, b), range = max - Math.min(r, g, b);
  if (range < 40) return -1;
  const hue = (60 * (max === r ? (g - b) / range : max === g ? 2 + (b - r) / range : 4 + (r - g) / range) + 360) % 360;
  const gaps = HUES.map((other) => Math.min(Math.abs(hue - other), 360 - Math.abs(hue - other)));
  return Math.min(...gaps) <= 25 ? gaps.indexOf(Math.min(...gaps)) : -1;
};

const all = [...parse(BRANDS).map((brand) => [...brand, bySlug, source]), ...parse(ASK_FIRST).map((brand) => [...brand, olderBySlug, older])];
const brands = all.map((entry) => {
  const folder = entry.pop(), known = entry.pop(), [slug, names, option = ""] = entry;
  // Disney+ was never in Simple Icons.
  const file = slug === "disneyplus" ? new URL("disneyplus.svg", import.meta.url) : `${folder}/icons/${slug}.svg`;
  const icon = slug === "disneyplus" ? { hex: "113CCF" } : known.get(slug);
  if (!icon) throw new Error(`simple-icons has no "${slug}"`);
  if (icon.license) throw new Error(`"${slug}" has its own license (${icon.license.type}): check it before shipping`);
  const path = spaceArcs(readFileSync(file, "utf8").match(/<path d="([^"]+)"/)[1]);
  const own = option.match(/^([0-9A-F]{6})\/([0-9A-F]{6})(?:\/([0-9A-F]{6}))?$/), hex = own?.[3] ?? icon.hex.toUpperCase();
  const light = own ? [own[1], own[2]] : [hex, 1.05 / (luminance(hex) + 0.05) >= 2 ? "FFFFFF" : "000000"];
  // A near-black logo would vanish on a dark background, so there it turns white, as those services do themselves.
  const flips = luminance(hex) < 0.06;
  // Pure black makes a much heavier tile than any color does, so black brands get a gray as light as the rest.
  const channels = [0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16)), gray = flips && Math.max(...channels) - Math.min(...channels) < 16;
  return { slug, names: names.split(",").map((name) => name.trim()), exact: option === "exact", light,
    dark: flips && !own ? ["FFFFFF", hex] : light, tint: gray ? "5E5E5E" : hex, darkTint: gray ? "999999" : flips ? mixWithWhite(hex, 0.75) : hex, lookalike: lookalike(hex), path };
});

const note = "Generated by web/scripts/build-brands.mjs from Simple Icons (CC0). Logos are trademarks of their owners.";
const js = brands.map((b) => `    ${JSON.stringify([b.slug, b.names, b.exact, ...b.light, ...b.dark, b.tint, b.darkTint, b.lookalike, b.path])},`).join("\n");
writeFileSync(new URL("../public/app/brands.js", import.meta.url), `// ${note}
// The logos of well-known subscriptions, matched by name on this device.
globalThis.PocketBrands = (() => {
  const brands = [
${js}
  ].map(([slug, names, exact, bg, fg, darkBg, darkFg, tint, darkTint, lookalike, path]) => ({ slug, names, exact, bg, fg, darkBg, darkFg, tint, darkTint, lookalike, path }));

  // Words that follow a service's name without changing which service it is.
  const planWords = new Set("plus premium pro family duo student individual personal basic standard ultimate business team teams one monthly yearly annual annually month year subscription membership plan".split(" "));

  // The service a subscription's name refers to: "Netflix Premium" is Netflix. The longest name wins, so "Apple Music" isn't Apple.
  function named(label) {
    const text = label.normalize("NFD").toLowerCase().replace(/\\p{Mn}/gu, "").replace(/[^a-z0-9]+/g, " ").trim();
    let best, length = 0;
    for (const brand of brands) {
      for (const name of brand.names) {
        if (name.length <= length) continue;
        const found = brand.exact
          ? text === name || (text.startsWith(\`\${name} \`) && text.slice(name.length + 1).split(" ").every((word) => planWords.has(word)))
          : \` \${text} \`.includes(\` \${name} \`);
        if (found) { best = brand; length = name.length; }
      }
    }
    return best;
  }

  return { brands, named };
})();
`);
const color = (hex) => `0x${hex}`;
writeFileSync(new URL("../../mac/Sources/PocketCore/BrandData.swift", import.meta.url), `// ${note}

extension Brand {
    public static let all: [Brand] = [
${brands.map((b) => `        Brand(slug: "${b.slug}", names: [${b.names.map((n) => `"${n}"`).join(", ")}], exact: ${b.exact}, light: Colors(background: ${color(b.light[0])}, logo: ${color(b.light[1])}, tint: ${color(b.tint)}), dark: Colors(background: ${color(b.dark[0])}, logo: ${color(b.dark[1])}, tint: ${color(b.darkTint)}), lookalike: ${b.lookalike}, path: "${b.path}"),`).join("\n")}
    ]
}
`);
console.log(`${brands.length} logos`);
