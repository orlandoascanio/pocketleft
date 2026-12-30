# Pocket for Mac: Feature Tour

Screenshots captured in December 2026 from the native macOS app using an isolated demo ledger in Light Mode. The Pocket Sync screens use the app's preview account; no real financial or account data is shown.

## Getting started

### 1. Set a starting balance

Choose the balance Pocket should track, switch between money on hand and an overdrawn balance, and select a currency. Everything is saved locally; connecting an account is optional.

![Pocket onboarding with starting-balance and currency fields](docs/features/01-onboarding-balance.png)

### 2. Start from the menu bar

After setup, Pocket confirms the balance that will appear in the macOS menu bar and offers a direct path to the first entry.

![Pocket onboarding completion showing the balance in the menu bar](docs/features/02-onboarding-ready.png)

## Menu bar

### 3. Quick entry and recent activity

The menu-bar panel shows money left and the current forecast, quick-add buttons, a transaction composer, payments waiting for confirmation, and recent entries. It also opens the full app, history, Plan, Subscriptions, Categories, and Settings.

![Pocket menu-bar panel with balance, quick-add buttons, entry composer, and recent activity](docs/features/03-menu-bar-panel.png)

### 4. Hide the balance

Balance privacy hides the amount in both the menu bar and Quick Entry while keeping quick-entry controls available. The balance can be revealed again from the panel.

![Pocket menu-bar panel with the balance hidden](docs/features/04-menu-bar-hidden-balance.png)

## Overview and entries

### 5. Overview

The main window brings together the current balance, a forecast card with the next bill or income, this month's spending by category, waiting payments, and searchable transaction history. Click Add or press Command-N to open quick entry with the quick-add buttons.

![Pocket overview with balance, forecast and spending cards, waiting payment, and history](docs/features/05-overview.png)

### 6. Confirm or skip a waiting payment

Expected income and unpaid expenses wait here without changing the balance. Confirming one opens fields for the actual amount and date; skipping dismisses that occurrence.

![Expanded waiting-payment card with actual amount and date fields](docs/features/06-waiting-confirm.png)

### 7. Schedule repeating income or bills

The detailed entry editor supports an amount, description, category, first payment date, spent/received direction, currency, and a repeating cadence. A repeating payment can also be limited to a fixed number of payments. An amount in another currency also shows what it counts as in yours, looked up at today’s rate and editable.

**Pay in installments** covers a purchase you pay off over time. Turn it on for a new entry, or edit a payment that's already in History to make it the first one. Enter how many payments there are, and Pocket shows the total and the payoff date, logs each payment on its day, and stops after the last.

![Entry editor configured for a monthly repeating rent payment](docs/features/07-entry-editor-repeating.png)

### 8. Track money that has not arrived

A one-time expected payment can be marked as waiting. Pocket keeps it visible until the money arrives, then records the real amount and date when it is confirmed.

![Entry editor configured for money that is still being awaited](docs/features/08-entry-editor-awaiting.png)

## History, search, and export

### 9. Search and filter transactions

Search by description and narrow the history by activity type, categories, and date. Pick several categories, such as food and transport, to see their combined total, and click a chip to take one off. The filtered total updates with the results, running balances remain visible, and the current view can be exported as CSV.

![Transaction history filtered to food, shopping, and transport spending, with a chip for each category, the combined total, and CSV export](docs/features/09-history-search-filter.png)

## Plan and forecast

### 10. Forecast the balance

Plan projects the balance over one month, three months, six months, or one year. It highlights the projected low point, upcoming scheduled payments, and runway. Drag the weekly amount to see where spending more or less leaves you: the slider marks what you usually spend and the most you can, and Pocket remembers your choice and shows what's left of it this week.

Beside the slider, set the day money comes in. Your money then only has to last until that day, so the limit, the balance, and Can I afford it? stop there. Payments after it stay on the chart, faded, because Pocket doesn't know how much is coming. If you plan the income with an amount instead, the forecast counts it and goes on.

With a planned income, Left until your next paycheck shows today's balance without the bills due first, and names what's coming. Pocket compares it with what you usually spend in that time and says whether it should last. The Coming up list includes paychecks, bills, and subscriptions, with controls to edit, skip, pause, or stop their schedules.

![Pocket Plan showing forecast ranges, projected balances, the weekly spending slider, money left until the next paycheck, everyday spending, and upcoming payments](docs/features/10-plan-forecast.png)

### 11. Check whether you can afford something

Enter a price and a day. Pocket says yes, tight, only if (you spend less than usual, or income you're waiting for arrives) or no (you couldn't cover your bills), and shows how your lowest balance and the final one would change. Nothing is saved unless you log it as spent or add it to the plan.

![The Can I afford it? card answering yes to a sixty-dollar purchase, with the lowest and final balances before and after it](docs/features/11-can-i-afford-it.png)

## Subscriptions

### 12. See what subscriptions cost and when they renew

Subscriptions opens with three figures: how many you have, what they cost per month, and what they cost per year. Well-known services show their logo. Any other subscription gets a color and its initial. Both stay the same in its tile, its renewal, and the year ahead. Pocket matches logos by name on your device, so it never sends your subscriptions anywhere to find one.

The cost map shows each subscription as a tile with its name and price. Bigger tiles cost more. Switch to Year to see yearly prices. Click a tile to cross it off and see what you'd save in a year without it. This is only a preview until you choose **I Stopped Paying**, which moves it to **Not paying now** and out of your totals and forecast. Past payments stay in History, and Resume brings it back. The same choice is in each renewal's details and ⋯ menu. Pocket can't cancel with the service for you.

Renewals lists every subscription by date, closest first, with the day it renews and what that renewal charges. Each group shows its total: overdue, the next 7 days, then month by month.

The year ahead shows what you'll have paid by any day of the next year. Drag across it to move through the days. Logos on the line mark renewals that don't come every month, and crossing off a tile lowers the line. Payments already filed under Subscriptions appear under **Found in your payments**, ready to add. Existing repeating payments can be added as subscriptions.

![Subscriptions view with the count, monthly and yearly cost, a map of tiles sized by cost, and renewals ordered by date](docs/features/12-subscriptions.png)

### 13. Add or edit a subscription

Set the subscription name, price, billing cycle, next renewal, and category. You can also limit how many renewals are left.

![Subscription editor for Netflix with price, renewal date, and monthly billing](docs/features/13-subscription-editor.png)

### 14. Set renewal reminders

Each subscription can have multiple reminders. A reminder can be scheduled a chosen number of days before renewal at a specific time; Pocket also indicates when a reminder time has already passed.

![Renewal reminder editor with two reminders for Netflix](docs/features/14-renewal-reminders.png)

## Categories and insights

### 15. Review spending and income by category

Categories opens with a cash-flow card comparing money in against money out, with a plain-English takeaway of what was left over or where spending went furthest. Stacked proportion bars cross-highlight with category rows below, each row previews its top entries (including Uncategorized items with a Review badge), and clicking any row opens a live category header above History. Month and All time controls move through your history.

![Categories and insights with cash-flow summary, interactive stacked proportion bar, category rows with top item previews, and income sources](docs/features/15-categories-insights.png)

## Data and settings

### 16. Configure Pocket and manage local data

Settings includes Pocket Sync, currency, quick-add button editing and ordering, balance privacy, Dock icon visibility, payment reminders, launch at login, and anonymous usage/crash-report preferences.

Choosing another currency switches the ledger from that day on. Pocket looks up the exchange rate, and you can change the rate or the new balance. Past payments and months stay in the currency they were paid in, and subscriptions stay in the currency they bill in. While no other currency has been used, you can change only the symbol instead.

The Your data section exports and imports Pocket backups, imports CSV or PDF bank statements, exports all entries as CSV, restores daily backups, reveals the data file in Finder, and offers a destructive start-over action. Backup and privacy text explains what stays on the Mac.

![Pocket Settings with sync, currency, quick-add buttons, general preferences, privacy, and data controls](docs/features/17-settings.png)

### 17. Import a bank statement

Statement import reads CSV and selectable-text PDF files. Pocket previews parsed dates, descriptions, and amounts, flags rows that look like existing entries, and starts likely duplicates unchecked. Rows can be selected individually before import, and the whole import can later be undone from Settings.

![Bank statement import preview showing parsed transactions and likely duplicates unchecked](docs/features/18-statement-import.png)

## Pocket Sync

### 18. Connect an account

A Mac can join an existing Pocket account with a six-digit pairing code, reuse an account already configured by Pocket Sync, or connect to a self-hosted server with its own address and publishable key.

![Pocket Sync connection sheet with pairing-code and server options](docs/features/19-pocket-sync-connect.png)

### 19. Manage sync and devices

The connected view shows sync status, server, a link to the web app, the main-key state, and paired devices. Devices can be added or removed, another pairing code can be created, and this Mac can be disconnected while retaining its local copy.

![Connected Pocket Sync settings showing sync status, server, paired devices, and device-management controls](docs/features/20-pocket-sync-connected.png)

### 20. Pair another device

Pocket generates a time-limited six-digit code for a phone or another computer. The sheet provides a QR code to scan with a phone, the web-app link, a copy button, a countdown to expiration, and a way to generate a new code.

![Pair-a-device sheet with a six-digit code, expiration countdown, and copy control](docs/features/21-pair-device.png)
