# Volley · tracking companion for Gmail and Apple Mail

Write in your regular mail app. Use Volley for selected tracked sends, possible opens and follow-ups. Ordinary Send and keyboard shortcuts stay untracked. Existing mail can’t be tracked retroactively.

[Website and downloads](https://alexstrugacz.github.io/volley/) · [Mac preview](https://github.com/alexstrugacz/volley/releases/download/v0.3.0/Volley.zip) · [Chrome extension](https://github.com/alexstrugacz/volley/releases/download/v0.3.0/Volley-Gmail.zip) · [Release checksums](https://github.com/alexstrugacz/volley/releases/tag/v0.3.0)

The 0.3.0 preview is for Apple silicon Macs with macOS 14 or later. It is signed locally and has no Apple notarization. macOS may block the downloaded app. See [Apple’s guidance on opening apps safely](https://support.apple.com/en-us/102445) or build from source with Xcode using the steps below. The demo works offline. Live tracking requires a self-hosted service, provider credentials and the appropriate permissions.

## Start here

1. Unzip the Mac download and place **Volley.app** in Applications. If building from source, open **dist/Volley.app**. Try **Track draft** (⌘T) → **Simulate tracked send**. Open the sample timeline, click **Simulate open**, set a reminder and **Mark replied**. Demo activity stays in memory. No mail is sent.
2. Click **Connect your mail** or **⌘, → Accounts**. Pick the provider that stores your drafts. Connecting another address uses the same setup screen. To refresh credentials, sign in with the same address again.
3. Choose **Set up tracking** to connect a Worker once for all accounts, then **Mail add-ons** for a Chrome or Mail shortcut. Only connected addresses are eligible for self-tests by default. See the privacy rules below for other recipients.

## Connect your accounts

### Gmail or Google Workspace

Select **Gmail → Continue with Google** in a configured build. Pick the account and approve draft and send access. The optional **Check for replies** switch adds Gmail metadata access. Volley verifies the Google email address and probes draft access before saving the credentials in Keychain. [Google desktop OAuth](https://developers.google.com/identity/protocols/oauth2/native-app) · [Gmail scopes](https://developers.google.com/workspace/gmail/api/auth/scopes)

**Personal builds without a Google client** show **Import JSON and continue** on first use. Subsequent accounts reuse a connected Gmail account’s client configuration. You don’t have to paste a client ID or secret.

1. In [Google Cloud](https://console.cloud.google.com/), choose your project and [enable Gmail API](https://console.cloud.google.com/apis/library/gmail.googleapis.com). Configure Google Auth Platform branding, audience and data access. Add the accounts you’ll test with as test users for an external project in Testing.
2. [Create a Desktop app OAuth client](https://console.cloud.google.com/auth/clients), download its JSON and choose the file in Volley. Keep the file outside this repository.
3. Complete Google sign-in. The app uses PKCE, a loopback redirect, openid, email and gmail.compose. To enable reply monitoring later, reconnect and choose reply checks. You can turn them off anytime in Accounts.

External projects in Testing can have short-lived refresh tokens. Reconnect if needed. A school or employer may block third-party clients. Respect its policies. Public distribution requires separate review of verification and data handling. [Google token expiration](https://developers.google.com/identity/protocols/oauth2#expiration) · [Workspace developer policy](https://developers.google.com/workspace/workspace-api-user-data-developer-policy)

### iCloud Mail

Select **iCloud Mail**. Enter your primary email or just the username for an @icloud.com address. With two-factor authentication enabled, open [Apple Account](https://account.apple.com/) → Sign-In and Security → App-Specific Passwords. Generate a password for Volley, paste it and click **Connect iCloud**. Keep your main Apple password private. This build uses IMAP over TLS on port 993 and authenticated SMTP with required STARTTLS on port 587. [Apple setup](https://support.apple.com/en-us/102525) · [App-specific passwords](https://support.apple.com/en-us/102654)

Disconnecting removes the account’s tracked activity and Keychain item. Provider mail stays intact. Revoke grants or passwords separately in provider settings. Stop any live trackers you want disabled before disconnecting.

## Add the shortcuts

### Gmail in Chrome

1. Put Volley in its permanent location. In **Mail add-ons**, click **Enable Chrome connection**. This registers this app’s path in your Chrome native messaging host directory. Repeat if you move the app. **Remove connection** reverses registration.
2. Unzip **dist/Volley-Gmail.zip** somewhere permanent or use **Show Gmail extension in Finder**. Open `chrome://extensions`, turn on Developer mode and **Load unpacked** the **Volley for Gmail** folder. Reload Gmail. The extension’s content script runs on Gmail and its local bridge requires nativeMessaging. [Chrome native messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging)
3. Compose and wait for Gmail to save. A toggle beside Send defaults on for candidates that pass initial checks. Gmail's **Send** and ⌘Return still send normally. Use **Send tracked** to open the native review. The extension passes sender, recipient and subject locally for checks. Only the review action adds the editor text for matching. A saved version must match uniquely. Volley checks eligibility again against the entire saved draft and asks for confirmation. Cancel for sensitive or commercial mail.
4. Confirm the sender, recipient and body on your Mac. **Send with tracking** sends once through Gmail. Close the compose window without resending. If the toolbar or matching fails, open the extension popup to use the saved-draft picker. External launch links open a picker and require **Find drafts**. [Gmail draft sending](https://developers.google.com/workspace/gmail/api/guides/drafts)

### Apple Mail on Mac

1. Save with ⌘S and wait for sync. Optional **Mail add-ons → Match my visible Apple Mail draft** uses Automation permission to check the sender, recipient and subject of a single visible draft when you invoke Volley. Leave that window open for matching. Local-only “On My Mac” drafts aren’t synced.
2. Use **Mail → Services → Track Saved Draft with Volley** or the menu-bar paper plane → **Track saved draft**. The picker supports iCloud and Gmail accounts. If no unique match appears, select the right account and saved version manually. [Apple Services documentation](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/SysServices/Articles/properties.html)
3. Review the saved body and recipient, then click **Send with tracking**. **An iCloud draft remains in Apple Mail after sending.** Check Sent and discard that draft to avoid resending it. Gmail consumes the saved draft.

## Read your activity

- ⌘K searches tracked mail. ⌘R refreshes activity. Click an account to filter it, then choose a send window of 24 hours, 7 days, 30 days or all time. Dashboard totals count messages. Possible opens, likely preloads and replies may overlap. No signal yet counts active messages with no detected request or reply.
- Click a row for the timeline, **History**, **Open original**, per-recipient exclusion or **Stop tracking**. Stopping a live tracker requires confirmation from its original service. **Mark as mine** excludes a request locally. Opening through Volley mutes the link for 45 seconds. This can hide simultaneous recipient activity. When Volley appends an iCloud Sent copy, it leaves the tracking image out. Views in other clients and cached copies can still cause signals.
- **People** groups by exact recipient address across accounts. **Heatmap** uses local time for each possible open on messages in the current date, search and account selection. **Weekly report** covers messages sent last Monday through Sunday with events up to the end of Sunday. Reports stay local.
- **Follow-ups** lists reminders across accounts. With reply checks enabled, review a draft with the three-day option or set a reminder from its timeline. An eligible reply or **Mark replied** clears the reminder. An open leaves it in place. Reminders never send emails.
- Reply checks run about every five minutes and on manual refresh. Gmail checks [thread metadata](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.threads/get). iCloud checks Inbox reply and reference headers. Volley looks for a later response from the same address and filters automated headers, common auto-response subjects, calendar mail and delivery reports. Replies to a different account, aliases, moved mail and responses with incomplete headers may be missed. A failed check withholds that account’s reminder alerts.
- In **Settings → Alerts & menu**, opt into first or repeat possible-open alerts, a local Monday summary for active weeks, default reminders and custom menu account, category and length. macOS notification previews can display names and subjects. Close the window to keep Volley in the menu bar. Quit stops refreshes. While running, Volley polls about every minute, or about every 15 seconds with notifications on. The Worker can receive requests while your Mac is asleep.

## Privacy and optional open activity

No tracking endpoint or third-party recipient authorizations are bundled. The demo shows examples of possible opens. In live mode, the optional service must be configured first. Only your linked addresses are initially eligible for self-tests. Review provider and organizational rules before using live mail.

The service receives a signed random token and stores the random ID, request timestamps and an explicit prefetch flag. It groups requests within 30 seconds and records at most 200 per link. A stop or temporary mute stores the random ID and suppression expiry. No subject, message body, address or mailbox credential goes to the Worker. The mapping stays on this Mac. Links expire after 30 days. The Worker prunes events older than 31 days daily. Turning tracking off affects new messages. Rotate or remove the server secret to invalidate old signed links. Local timestamps remain in the cache until you disconnect.

**A request is inconclusive.** Prefetching, forwarding, blocking, scanners and caching can cause false positives or missing events. A recipient may view a message without an image load. [Apple Mail Privacy Protection](https://support.apple.com/guide/mail/mlhlp1205/mac)

For other recipients, keep tracking off unless the actual jurisdiction, account policies, relationship and intended use have been reviewed for passive tracking without an inline notice. No blanket US clearance is assumed. The app cannot determine physical location or legal permission. The operator is responsible for the review. Never infer permission from an email domain. If circumstances change, remove the corresponding rule. Use Stop tracking on individual messages. Key rotation invalidates all existing signed links.

An optional UTF-8 JSON array in `~/Library/Application Support/Volley/reviewed.json` records individual decisions. Each entry contains exact lowercase `sender` and `recipient`, two-letter `senderState` and `recipientState` US codes, `provider` (Gmail or iCloud), `validUntil` (UTC ISO 8601 with seconds), `evidence` (reference to the specific review) and boolean `permitsNoNotice`. Missing, invalid, negative or expired reviews leave third-party mail untracked. Mark sensitive or commercial correspondence during review. Keyword exclusions are a secondary safeguard and can miss context. Group and automated parents are excluded. The sender can always opt out per message or account.

### Optional service setup

**Upgrading from 0.2** · Reapply `schema.sql` to the existing database before deploying the new Worker. This adds request history and suppression, preserves the old first-request table and imports legacy records. Keep your original key and Worker URL. The 0.3 app uses the v2 endpoints.

Use an account you control and check the provider plan and privacy terms first. The deployment steps create remote resources and may incur charges. They are independent of the app build. Use a recent Node 22 release or newer. Keep the same long, random ASCII secret in your password manager, Cloudflare and the Mac Keychain. Never add it to source control.

1. In the worker directory, authenticate and provision a D1 database.

```sh
cd worker
npx wrangler login
npx wrangler d1 create volley-events
```

2. Put the returned database ID in the existing DB binding in wrangler.toml. Keep only one DB binding. Choose a unique Worker name if necessary. Apply the schema, deploy, then enter the secret interactively. The Worker rejects requests before a secret of at least 32 characters is available.

```sh
npx wrangler d1 execute volley-events --remote --file=./schema.sql
npx wrangler deploy
npx wrangler secret put VOLLEY_KEY
```

3. Confirm request logging is disabled in the Cloudflare dashboard. The config disables Worker observability and invocation logs. Cloudflare still processes network traffic. D1 backups can outlive deletion for 7 days on Free or 30 days on Paid. Review retention for your account before using it. [D1 setup](https://developers.cloudflare.com/d1/get-started/) · [Worker secrets](https://developers.cloudflare.com/workers/configuration/secrets/) · [Logs](https://developers.cloudflare.com/workers/observability/logs/workers-logs/) · [D1 recovery](https://developers.cloudflare.com/d1/reference/time-travel/) · [Cloudflare privacy policy](https://www.cloudflare.com/privacypolicy/)
4. In **Settings → Privacy & tracking**, enter the HTTPS origin with no path and the same key. Click **Verify and connect**. Volley checks a random ID before saving. Connect two accounts you own. Send a harmless one-to-one message between them and check the Sent status. Load images in the receiving account and refresh Volley. Confirm the timeline records a possible open or flagged preload. A fresh request after 30 seconds can produce another event, although cached images may produce none. Send an untracked control using your mail app’s regular Send button and check that it stays out of the dashboard. If a provider prefetches, the first request can appear earlier.

## Build and verify

Use Xcode with the macOS SDK selected. Open Package.swift in Xcode for development. The bundle script creates a local ad-hoc signature and an icon. Distribution signing and notarization are separate.

```sh
swift test
node --test Tests/gmail.test.mjs worker/worker.test.mjs
./scripts/build-app.sh
open dist/Volley.app
```

To provide Google sign-in out of the box, the app owner can build with `VOLLEY_GOOGLE_CLIENT=/path/to/desktop-client.json ./scripts/build-app.sh`. This embeds the desktop public client ID and optional desktop client secret, which are readable by anyone with the app. Use only a dedicated Desktop client. Never bundle user tokens, a confidential web client or the Worker key. The default build includes no client configuration.

The Worker tests use Node’s built-in SQLite support to run the schema and queries with a local D1 adapter. No credentials, live email or Cloudflare account are used by these tests.

## Website

GitHub Pages publishes the static site in [docs](docs) from the main branch. Preview with `python3 -m http.server 8000 --bind 127.0.0.1 --directory docs`. The interactive preview uses fictional data. Download links are versioned GitHub Release assets. When releasing a new version, publish only the unconfigured app and extension ZIPs, regenerate the checksums and update the links in the site and README.

## Current limits

- **Live use needs setup.** No credentials, deployed Worker, reviewed third-party contacts or browser installation are included. The Mac build is locally signed. The browser tests use a small simulated compose toolbar. Live delivery and integration with a particular account need separate verification.
- Volley loads up to ten saved drafts on request for the selected account. It rechecks the selected draft’s ID and content digest before sending. Do not edit in another device during review. If delivery is uncertain, check Sent before retrying.
- Simple one-to-one plain text or HTML drafts up to 1 MB are supported. The app rebuilds a multipart message with an HTML image and a text alternative. Specialized headers and complex formatting may change. Use normal Send for attachments, embedded files, aliases, CC/BCC, protected mail, sensitive messages or campaigns.
- Preloads are identified only through explicit purpose headers. Other requests are possible opens, never confirmed reads. A reply is separate evidence. Opening a saved copy yourself may trigger a signal.
- Drafts are held in memory while reviewing. The activity cache in `~/Library/Application Support/Volley/mail.sqlite` holds local metadata including recipient, account, subject, times, IDs and the link token ID. New tracking records omit plain text and HTML bodies. This revision does not purge older mailbox data from the earlier prototype. Keychain holds credentials and the Worker key.
