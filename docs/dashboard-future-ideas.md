# Dashboard — Future Ideas

Candidate metrics and features for evolving/improving the dashboards. Items are
grouped by effort and by whether they reuse columns/tables that already exist in
GovWifi Admin (`db/schema.rb` and `rr_govwifi.sessions`).

> These are **proposals**, not commitments. Each item notes the data source and the
> rough shape of the insight. Pick, scope, and implement incrementally — keep
> lint-clean and follow the conventions in [`dashboard-architecture.md`](dashboard-architecture.md).

## 1. Authentication & troubleshooting signals (`rr_govwifi.sessions`)

The `sessions` table already carries everything needed: `start`, `stop`, `siteIP`,
`username`, `mac`, `ap`, `building_identifier`, `success`, `task_id`,
`authentication_reply`, `cert_name`, `cert_serial`, `cert_issuer`, `cert_subject`,
`eap_type`, `ssl_username`.

- **Week-over-week trends (7d vs prior 7d):** split the existing 14-day scan into
  days 1–7 vs days 8–14 for volume delta (e.g. `+14%` / `-65%`) and success-rate
  delta (e.g. `-4.2 pts`) at zero extra SQL cost.
- **"Gone quiet" detector:** flag IPs/locations with steady traffic in the prior
  7–14 days but 0 requests in the last 24–48 hours — surfaces broken firewall rules,
  WLC changes, or shared-secret mismatches days before the 10-day `inactive?`
  threshold.
- **Failure root-cause breakdown (`authentication_reply`):** group failed sessions
  (7d) by `authentication_reply` so admins see _why_ auth fails (invalid
  credentials vs TLS handshake vs bad shared secret) instead of reading raw logs.
- **Retry storms / noisy clients (`mac`):** surface top failing MAC addresses and
  concentration (e.g. "3 devices account for 74% of all failed attempts").
- **Access point insights (`ap`):** failing APs (group failures by `ap`) and active
  AP count per location/org (`COUNT(DISTINCT ap)`).
- **Peak connection hours (`HOUR(start)`):** time-of-day distribution (UTC) over 7d
  for scheduling maintenance / RADIUS secret rotations during low-traffic windows.
- **EAP protocol mix (`eap_type`):** breakdown of PEAP / TLS / TTLS where populated,
  complementing the MSCHAP vs EAP-TLS split.

## 2. Certificate impact & rotation readiness (`certificates` + `sessions`)

- **Active usage / blast radius per certificate:** cross-reference uploaded
  certificates with recent `sessions` (`cert_issuer` / `cert_subject` / `cert_name`
  / `cert_serial`) over 7d / 14d:
  - Expiring soon + active devices → high-priority rotation warning.
  - Expired / legacy cert + 0 devices seen → safe-to-remove signal.
- **EAP-TLS failure breakdown:** group failed certificate authentications
  (`username IS NULL`) by `cert_issuer` and `authentication_reply` to catch MDM /
  device-certificate deployment issues early.

## 3. Location & configuration hygiene (Admin DB — cheap queries)

- **"Unknown" postcode locations:** `Location` permits `postcode == "unknown"`.
  Highlighting these encourages accurate location / GovWifi coverage records.
- **Recent configuration activity:** a compact feed of recently added locations,
  IPs, and certificates (`created_at` within 14–30 days).
- **Single-IP vs multi-IP locations:** a resilience indicator for sites relying on a
  single egress/authenticator IP vs redundant IPs.

## 4. Account & access security posture (Admin DB — Administrator role)

- **Locked team member accounts (`users.locked_at`):** alert admins when a colleague
  is currently locked out.
- **2FA adoption (`encrypted_otp_secret_key`):** confirmed team members with 2FA
  enabled vs not yet configured.
- **Stale invitations:** pending invitations older than 14 days, with a direct
  **Resend invite** link.
- **Current user security summary:** the signed-in admin's own last sign-in time/IP
  and multi-org context.

## 5. Stretch / future ideas (require schema addition or external fetch)

- **Live GovWifi service status indicator:** cached background fetch from
  `https://status.wifi.service.gov.uk` to show operational status or an active
  incident banner inline.
- **RADIUS secret key rotation age:** add `radius_secret_key_rotated_at` to
  `locations` (note: `updated_at` also changes on address edits) to support
  periodic key-rotation policies.
- **Lightweight organisation audit log:** persist key admin events (IP added/removed,
  secret key rotated, certificate added/removed, MOU signed, member role changed) to
  power a true "Recent changes" feed.

## 6. Cross-cutting improvements

- **Info hierarchy:** settle what belongs above the fold vs in tabs vs on dedicated
  pages, especially for the standard (non-administrator) network admin.
- **Empty / onboarding orgs:** decide how `HomeController#index` routes users on
  sign-in (including empty/onboarding orgs) — the network admin's setup checklist is
  a partial step in this direction.
- **Consolidate the two dashboards' attention logic** — the network admin and super
  admin helpers already duplicate the same "add_*_attention_item" pattern; a shared
  builder could reduce drift.
- **Metrics model unification:** `Dashboard::OrganisationMetrics` and
  `SuperAdmin::DashboardMetrics` share a lot (batching, timings, windows); a shared
  base could reduce duplication — but only if it doesn't add coupling to the
  read-replica batching pattern.
