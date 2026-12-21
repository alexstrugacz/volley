# Volley · tracking companion for Gmail and Apple Mail

Write in your regular mail app. Use Volley for selected tracked sends, possible opens and follow-ups. Ordinary Send and keyboard shortcuts stay untracked. Existing mail can’t be tracked retroactively.

[Website and downloads](https://alexstrugacz.github.io/volley/) · [Mac preview](https://github.com/alexstrugacz/volley/releases/download/v0.4.0/Volley.zip) · [Chrome extension](https://github.com/alexstrugacz/volley/releases/download/v0.4.0/Volley-Gmail.zip) · [Release checksums](https://github.com/alexstrugacz/volley/releases/tag/v0.4.0)

The 0.4.0 preview is for Apple silicon Macs with macOS 14 or later. It is signed locally and has no Apple notarization. macOS may block the downloaded app. See [Apple’s guidance on opening apps safely](https://support.apple.com/en-us/102445) or build from source with Xcode using the steps below. The demo works offline. [Volley hosted tracking](https://volley-tracking.alexstrugacz293399.chatgpt.site) connects automatically after account sign-in on new installations. See the [privacy notice](https://alexstrugacz.github.io/volley/privacy.html).

## Start here

1. Unzip the Mac download and place **Volley.app** in Applications. If building from source, open **dist/Volley.app**. Try **Track draft** (⌘T) → **Simulate tracked send**. Open the sample timeline, click **Simulate open**, set a reminder and **Mark replied**. Demo activity stays in memory. No mail is sent.
2. Click **Connect your mail** or **⌘, → Accounts**. Pick the provider that stores your drafts. Connecting another address uses the same setup screen. To refresh credentials, sign in with the same address again.
3. Save a draft, click **Track draft** and review it in Volley. No server configuration or browser extension is required. For third-party messages, confirm explicit prior consent and permission for the individual message. Volley adds a visible notice in this mode. If unsure, send normally. Existing self-hosted connections are preserved. To switch, use **Settings → Privacy & tracking → Use Volley hosted tracking**.

## Connect your accounts

### Updating and restoring Keychain access

Quit Volley, replace the old app in Applications and open the new copy. Starting with 0.4.1, background checks pause quietly if macOS requires permission for a saved credential. If the sidebar shows **Keychain paused**, unlock your Mac and choose **Settings → Accounts → Restore access** for the affected item. Mail and hosted tracking use separate credentials.

macOS may ask for your login keychain password when you explicitly restore access. Enter it only in the macOS prompt for a copy of Volley you trust. A one-time grant can leave subsequent checks paused. You can cancel and keep browsing saved history. Locally signed builds can need permission again after an update.

### Gmail or Google Workspace

The public preview supports personal Gmail accounts with [Google app passwords](https://support.google.com/accounts/answer/185833). After enabling 2-Step Verification, [generate an app password](https://myaccount.google.com/apppasswords) named Volley and enter it with your Gmail address. Never use your normal Google password. An app password grants broad mail access. Some accounts and organizations prohibit them. If yours does, use your provider’s approved client. Google recommends OAuth where available. Public browser sign-in is pending Google configuration and verification.

**Google sign-in in test builds** · Select **Gmail → Sign in with Google** in a configured build. Pick an account listed as a tester in Google Cloud and approve draft and send access. The optional **Check for replies** switch adds Gmail metadata access. Volley verifies the Google email address and probes draft access before saving the credentials in Keychain. **More options** lets you switch to a provider-generated app password on eligible accounts. [Google desktop OAuth](https://developers.google.com/identity/protocols/oauth2/native-app) · [Gmail scopes](https://developers.google.com/workspace/gmail/api/auth/scopes)

If you manage a Google Cloud project, select **Advanced → Use a Google Desktop client** to import its JSON. Subsequent accounts reuse a connected Gmail account’s client configuration. You don’t have to paste a client ID or secret.

1. In [Google Cloud](https://console.cloud.google.com/), choose your project and [enable Gmail API](https://console.cloud.google.com/apis/library/gmail.googleapis.com). Configure Google Auth Platform branding, audience and data access. Add the accounts you’ll test with as test users for an external project in Testing.
2. [Create a Desktop app OAuth client](https://console.cloud.google.com/auth/clients), download its JSON and choose the file in Volley. Keep the file outside this repository.
3. Complete Google sign-in. The app uses PKCE, a loopback redirect, openid, email and gmail.compose. To enable reply monitoring later, reconnect and choose reply checks. You can turn them off anytime in Accounts.

External projects in Testing can have short-lived refresh tokens. Reconnect if needed. A school or employer may block third-party clients. Respect its policies. Public distribution requires separate review of verification and data handling. [Google token expiration](https://developers.google.com/identity/protocols/oauth2#expiration) · [Workspace developer policy](https://developers.google.com/workspace/workspace-api-user-data-developer-policy)

### iCloud Mail

Select **iCloud Mail**. Enter your primary email or just the username for an @icloud.com address. With two-factor authentication enabled, open [Apple Account](https://account.apple.com/) → Sign-In and Security → App-Specific Passwords. Generate a password for Volley, paste it and click **Connect iCloud**. Keep your main Apple password private. This build uses IMAP over TLS on port 993 and authenticated SMTP with required STARTTLS on port 587. [Apple setup](https://support.apple.com/en-us/102525) · [App-specific passwords](https://support.apple.com/en-us/102654)

Disconnecting erases the account’s linked hosted activity, local tracking records and Keychain item. Provider mail stays intact. The current Google-enabled build also requests revocation of the Google grant, which can sign other Macs out of that account in Volley. If this fails, remove access at [Google Account connections](https://myaccount.google.com/connections). Revoke app passwords separately in provider settings. Stop any live trackers you want disabled before disconnecting.

## Add the shortcuts

### Gmail in Chrome

1. Put Volley in its permanent location. In **Mail add-ons**, click **Enable Chrome connection**. This registers this app’s path in your Chrome native messaging host directory. Repeat if you move the app. **Remove connection** reverses registration.
2. Unzip **dist/Volley-Gmail.zip** somewhere permanent or use **Show Gmail extension in Finder**. Open `chrome://extensions`, turn on Developer mode and **Load unpacked** the **Volley for Gmail** folder. Reload Gmail. The extension’s content script runs on Gmail and its local bridge requires nativeMessaging. [Chrome native messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging)
3. Compose and wait for Gmail to save. A toggle beside Send defaults on for candidates that pass initial checks. Gmail's **Send** and ⌘Return still send normally. Use **Send tracked** to open the native review. The extension passes sender, recipient and subject locally for checks. Only the review action adds the editor text for matching. A saved version must match uniquely. Volley checks eligibility again against the entire saved draft and asks for confirmation. Cancel for sensitive or commercial mail.
4. Confirm the sender, recipient and body on your Mac. **Send with tracking** sends once through Gmail. Close the compose window without resending. If the toolbar or matching fails, open the extension popup to use the saved-draft picker. External launch links open a picker and require **Find drafts**. [Gmail draft sending](https://developers.google.com/workspace/gmail/api/guides/drafts)

### Apple Mail on Mac

1. Save with ⌘S and wait for sync. Optional **Mail add-ons → Match my visible Apple Mail draft** uses Automation permission to check the sender, recipient and subject of a single visible draft when you invoke Volley. Leave that window open for matching. Local-only “On My Mac” drafts aren’t synced.
2. Use **Mail → Services → Track Saved Draft with Volley** or the menu-bar paper plane → **Track saved draft**. The picker supports iCloud and Gmail accounts. If no unique match appears, select the right account and saved version manually. [Apple Services documentation](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/SysServices/Articles/properties.html)
3. Review the saved body and recipient, then click **Send with tracking**. **An iCloud draft remains in Apple Mail after sending.** Check Sent and discard that draft to avoid resending it. The Gmail API consumes a draft when sending via OAuth. App-password sends leave the original draft in the mail app. Discard it after checking Sent.

## Read your activity

- ⌘K searches tracked mail. ⌘R refreshes activity. Click an account to filter it, then choose a send window of 24 hours, 7 days, 30 days or all time. Dashboard totals count messages. Possible opens, likely preloads and replies may overlap. No signal yet counts active messages with no detected request or reply.
- Click a row for the timeline, **History**, **Open original**, per-recipient exclusion or **Stop tracking**. Stopping a live tracker requires confirmation from its original service. **Mark as mine** excludes a request locally. Opening through Volley mutes the link for 45 seconds. This can hide simultaneous recipient activity. When Volley appends an iCloud Sent copy, it leaves the tracking image out. Views in other clients and cached copies can still cause signals.
- **People** groups by exact recipient address across accounts. **Heatmap** uses local time for each possible open on messages in the current date, search and account selection. **Weekly report** covers messages sent last Monday through Sunday with events up to the end of Sunday. Reports stay local.
- **Follow-ups** lists reminders across accounts. With reply checks enabled, review a draft with the three-day option or set a reminder from its timeline. An eligible reply or **Mark replied** clears the reminder. An open leaves it in place. Reminders never send emails.
- Reply checks run about every five minutes and on manual refresh. Gmail OAuth checks [thread metadata](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.threads/get). The Google sign-in build shows the last successful header check for each thread in its timeline during the current session. App-password accounts check Inbox reply and reference headers. Volley looks for a later response from the same address and filters automated headers, common auto-response subjects, calendar mail and delivery reports. Replies to a different account, aliases, moved mail and responses with incomplete headers may be missed. A failed check withholds that account’s reminder alerts.
- In **Settings → Alerts & menu**, opt into first or repeat possible-open alerts, a local Monday summary for active weeks, default reminders and custom menu account, category and length. macOS notification previews can display names and subjects. Close the window to keep Volley in the menu bar. Quit stops refreshes. While running, Volley polls about every minute, or about every 15 seconds with notifications on. The Worker can receive requests while your Mac is asleep.

## Privacy and optional open activity

The [hosted service](worker/hosted/service.mjs) runs on a Cloudflare Worker with D1. It uses a random Keychain credential per installation, scoped server-side by its digest. The service creates an independent random image token for each message. The email never contains the management credential. Installations can access only their own records. These credentials identify installations, not verified human identities. The public registration API caps issuance at 30 links per installation and 3,000 total per rolling day. These are preview limits and do not prevent all abuse.

The service stores opaque IDs, access and image-token digests, creation time, observed request timestamps, explicit prefetch flags and suppression state. It groups requests within 30 seconds and records at most 200 per link. No subject, message body, email address or mailbox credential goes to the service. Links and online access expire after 30 days. Physical deletion runs in batches when new links are issued. Expired rows can persist when idle. Backups and infrastructure logs may have independent retention. Disconnecting an account requests erasure of its tracked hosted data. Stop tracking disables new events and preserves past history.

**A request is inconclusive.** Prefetching, forwarding, blocking, scanners and caching can cause false positives or missing events. A recipient may view a message without an image load. [Apple Mail Privacy Protection](https://support.apple.com/guide/mail/mlhlp1205/mac)

Outside your own accounts, the default path requires prior explicit recipient consent and permission under the applicable rules, confirmed by the sender for each message. The sender’s confirmation is not independent evidence of consent. This mode adds a visible tracking notice in both message formats. Only an existing documented review may authorize the separate no-notice path. No blanket US clearance is assumed. The app cannot determine physical location or legal permission. The operator is responsible for the review. Never infer permission from an email domain. If circumstances change, remove the corresponding rule. Use Stop tracking on individual messages. Key rotation invalidates signed links on a self-hosted v2 server.

An optional UTF-8 JSON array in `~/Library/Application Support/Volley/reviewed.json` records individual decisions. Each entry contains exact lowercase `sender` and `recipient`, two-letter `senderState` and `recipientState` US codes, `provider` (Gmail or iCloud), `validUntil` (UTC ISO 8601 with seconds), `evidence` (reference to the specific review) and boolean `permitsNoNotice`. Missing, invalid, negative or expired reviews never authorize notice-free third-party tracking. Mark sensitive or commercial correspondence during review. Keyword exclusions are a secondary safeguard and can miss context. Group and automated parents are excluded. The sender can always opt out per message or account.

### Optional service setup

Skip this section when using the built-in service. These steps are for a separate self-hosted v2 installation only.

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
node --test Tests/gmail.test.mjs worker/worker.test.mjs worker/hosted/service.test.mjs
./scripts/build-app.sh
open dist/Volley.app
```

The default build includes no client configuration. To test Google sign-in, keep the Desktop client and the configured build outside the public release directory.

```sh
VOLLEY_GOOGLE_CLIENT="/path/to/desktop-client.json" \
VOLLEY_OUTPUT_DIR="$HOME/Library/Application Support/Volley/Developer" \
./scripts/build-app.sh
```

The app contains the desktop client ID and any desktop client secret. Anyone with a copy of that build can read them. Use only a dedicated Desktop client. Never bundle user tokens, a confidential web client or the Worker key. Keep testing builds private and complete Google's review before distributing a Google-enabled release.

The Worker tests use Node’s built-in SQLite support to run the schema and queries with a local D1 adapter. Local tests do not use live mail. Run `VOLLEY_CHECK_HOST=1 swift test` or `node worker/hosted/check.mjs https://volley-tracking.alexstrugacz293399.chatgpt.site` to test the hosted service using a temporary generated key and synthetic message ID.

## Website

GitHub Pages publishes the static site in [docs](docs) from the main branch. Preview with `python3 -m http.server 8000 --bind 127.0.0.1 --directory docs`. The interactive preview uses fictional data. Download links are versioned GitHub Release assets. When releasing a new version, publish only the unconfigured app and extension ZIPs, regenerate the checksums and update the links in the site and README.

## Current limits

- **Live use needs setup.** No credentials, reviewed third-party contacts or browser installation are included. The live hosted Worker has been tested with synthetic events. The Mac build is locally signed. The browser tests use a small simulated compose toolbar. Live delivery and integration with a particular account need separate verification.
- Volley loads up to ten saved drafts on request for the selected account. It rechecks the selected draft’s ID and content digest before sending. Do not edit in another device during review. If delivery is uncertain, check Sent before retrying.
- Simple one-to-one plain text or HTML drafts up to 1 MB are supported. The app rebuilds a multipart message with an HTML image and a text alternative. Specialized headers and complex formatting may change. Use normal Send for attachments, embedded files, aliases, CC/BCC, protected mail, sensitive messages or campaigns.
- Preloads are identified only through explicit purpose headers. Other requests are possible opens, never confirmed reads. A reply is separate evidence. Opening a saved copy yourself may trigger a signal.
- Drafts are held in memory while reviewing. The activity cache in `~/Library/Application Support/Volley/mail.sqlite` holds local metadata including recipient, account, subject, times, IDs and the link token ID. New tracking records omit plain text and HTML bodies. This revision does not purge older mailbox data from the earlier prototype. Keychain holds credentials and the Worker key.
