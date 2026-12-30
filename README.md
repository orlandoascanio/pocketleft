# Pocket (PocketLeft)

Pocket is a free, open-source, offline-first expense tracker. On Mac, your balance stays visible in the menu bar. Enter income and expenses by hand, track upcoming bills and subscriptions, and see what will be left — with no bank login and no account required.

Local data stays on your device. If you want the same ledger across devices, pair them through optional Pocket Sync or [host your own sync server](SELF-HOSTING.md) on Supabase. On Mac, anonymous usage counts and crash reports never include financial data and can be disabled in Settings ([privacy details](https://pocketleft.app/privacy/#mac-app)).

[Website](https://pocketleft.app/) · [Web App](https://pocketleft.app/app/) · [Guides](https://pocketleft.app/guides/) · [Mac Feature Tour](FEATURES.md) · [Changelog](https://pocketleft.app/changelog/) · [License](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="web/public/media/overview-1-8-5-dark.webp">
  <img src="web/public/media/overview-1-8-5-light.webp" alt="Pocket for Mac showing the current balance, forecast, spending by category, and recent activity" width="720">
</picture>

## Get started

| Platform | How to get started |
| --- | --- |
| **macOS 14+** | Download [Pocket.dmg](https://github.com/orlandoascanio/pocketleft/releases/latest/download/Pocket.dmg), drag Pocket to Applications, and launch it to show your balance in the menu bar. Supports Apple Silicon and Intel. |
| **Windows 11** | Download the Windows preview from [GitHub Releases](https://github.com/orlandoascanio/pocketleft/releases) and open Pocket from the system tray. See the [Windows guide](windows/README.md). |
| **Web** | Open the [web app](https://pocketleft.app/app/) and enter a six-digit pairing code from a connected device. Can be added to your phone's home screen. |
| **iOS & Android** | Build and run the React Native app from source. See the [mobile guide](mobile/README.md). |

## Features

- **Manual tracking, any currency:** Log one-time, repeating, or installment transactions and confirm expected income when it arrives. Switch currencies without altering past payments.
- **Forecasting & affordability:** Project your balance 1 to 12 months ahead from scheduled income, bills, and typical everyday spending. Use **Can I afford it?** in Plan to test a purchase before saving anything.
- **Subscriptions & reminders:** Track recurring services, see monthly and yearly totals, preview what cancelling saves, and schedule renewal reminders on desktop.
- **History, categories, and data portability:** Search and filter history, review category breakdowns, export CSV or JSON backups, and import CSV or PDF bank statements on Mac (with duplicate detection and full-import undo).
- **Local-first with optional sync:** Keep everything in a local file, or pair devices through Pocket Sync using your own Supabase project ([self-hosting guide](SELF-HOSTING.md)).

## Repository layout

| Directory | Contents |
| --- | --- |
| [`mac/`](mac/) | Native SwiftUI menu bar app, `PocketCore` money engine, and tests |
| [`windows/`](windows/) | Windows 11 system tray app, WebView2 wrapper, and NSIS installer |
| [`mobile/`](mobile/) | React Native and Expo app for iOS and Android |
| [`web/`](web/) | Next.js website (`pocketleft.app`) and [paired browser client](web/public/app/) |
| [`supabase/`](supabase/) | Pocket Sync PostgreSQL migrations and database tests |
| [`design/`](design/) | App icon sources and icon/DMG asset generators |
| [`docs/`](docs/) | Feature tour screenshots, release runbook, and GitHub Pages redirects |

## Local development

### macOS app

Requires Xcode or its Command Line Tools on macOS 14 or later. The launch command below opens an isolated temporary ledger so it will not touch your personal data.

```sh
cd mac
swift test
POCKET_DATA_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pocket-dev.XXXXXX")" POCKET_OPEN=main swift run Pocket
```

### Website and browser client

Requires Node.js 24. Run from the repository root:

```sh
npm --prefix web ci
npm --prefix web run dev
```

Open [localhost:3000](http://localhost:3000) for the site or [localhost:3000/app/](http://localhost:3000/app/) for the browser client. Run `npm --prefix web run check` before pushing changes to verify types, privacy/consent rules, subscription logic, and release version consistency.

### Mobile, Windows, and Sync server

- **Mobile (iOS / Android):** See [`mobile/README.md`](mobile/README.md) for Expo setup, tests, and simulator builds.
- **Windows:** See [`windows/README.md`](windows/README.md) for building the NSIS installer with .NET 10 and Node.js.
- **Sync database:** See [`SELF-HOSTING.md`](SELF-HOSTING.md) for applying [`supabase/migrations/`](supabase/migrations/) and running `./supabase/tests/run.sh`.

## Releasing

See [`docs/RELEASING.md`](docs/RELEASING.md) for building signed desktop installers, deploying the website, shipping mobile builds, and applying sync migrations.

## Issues and contributions

Report a bug or suggest an idea with the [feedback form](https://pocketleft.app/feedback/), no account needed, or on [GitHub Issues](https://github.com/orlandoascanio/pocketleft/issues). Pull requests are welcome. Please run the relevant test suite (`swift test`, `npm --prefix web run check`, or `npm --prefix mobile test`) before opening a pull request.

## License

Released under the [MIT License](LICENSE).
