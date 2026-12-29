# Network Admin Dashboard — Playground & Findings

Branch: `feature/dashboard`

**Last updated:** started via `make serve-no2fa`

## 1. Context & Approach

GovWifi Admin currently has no landing dashboard when users sign in (`HomeController#index` redirects directly to `ips_path`, `new_organisation_settings_path`, or `super_admin_organisations_path`).

We identified **two distinct dashboard experiences**:

1. **Network Admin Dashboard** (organisation-scoped, role-aware across `Administrator`, `Manage locations`, and `View only`) — **current focus**
2. **Super Admin Dashboard** (platform-wide health, growth, governance, and operations) — **deferred until Network Admin dashboard is settled**

To experiment safely with real queries and GOV.UK Design System patterns without breaking existing login redirects or feature specs, we built a **non-disruptive playground** at `/dashboard` (`HomeController#index` remains untouched for now).

---

## 2. Current Playground Implementation

### Local Environment & Seeded Test Organisations

- Start server (2FA bypassed): `make serve-no2fa` (`http://localhost:8080`)
- Enrich dev database with playground scenarios:
  ```bash
  docker compose -f docker-compose.yml -f docker-compose.development.yml exec -T app bundle exec rails dashboard:seed_playground
  ```
- Login: `test@gov.uk` / `password`
- `web_console` in `app/views/layouts/application.html.erb` has been disabled for clean visual testing.

Three organisations are available via **Switch organisation** to test different states:

| Organisation                                 | Purpose / State                                                                                                                                                                                                                                                                            |
| -------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **UKTI Education**                           | Active org with mixed alerts: unsigned MOU, CBA enabled (valid, expiring, expired, and pending 6am certificates), degraded IP (<80% auth success with RADIUS reject replies), pending 6am IP, inactive/unused IPs, locations with 0 IPs, pending invitations, and a dormant administrator. |
| **Accelerated Access Review**                | Healthy, steady-state org: signed MOU, 2+ active admins, active traffic, "All clear" attention banner, collapsed setup checklist, CBA disabled.                                                                                                                                            |
| **Academy for Social Justice Commissioning** | Empty onboarding org: 0 locations/IPs, full setup task list visible.                                                                                                                                                                                                                       |

### Architecture & Key Files

- **Route & Navigation**:
  - `GET /dashboard` (`config/routes.rb` -> `DashboardsController#show`)
  - Left sidebar link added in `app/views/shared/sidebar/_default.html.erb` and tracked in `ApplicationController#update_active_sidebar_path`
- **Role Context & Playground Switcher**:
  - `app/models/dashboard/role_context.rb` — encapsulates permission checks (`Administrator`, `Manage locations`, `View only`) and supports `?preview_role=` in development / for super admins.
- **Metrics Aggregator**:
  - `app/models/dashboard/organisation_metrics.rb` — batches Admin DB queries and Read Replica (`Session`) queries cleanly (zero N+1 / Bullet warnings) and records per-database query timings (`timings[:admin_db_ms]`, `timings[:session_db_ms]`).
- **GOV.UK ViewComponents & Partials**:
  - `app/components/dashboard/metric_tile_component.{rb,html.erb}` — 2x2 "At a glance" KPI tiles + CBA status strip
  - `app/components/dashboard/attention_list_component.{rb,html.erb}` — severity-ranked, role-aware "Needs attention" items
  - `app/views/dashboards/_setup_checklist.html.erb` — `govuk_task_list` (prominent when incomplete, collapsed into `govuk_details` once complete)
  - `app/views/dashboards/show.html.erb` + tabbed sections (`govuk_tabs`):
    - `_activity_tab.html.erb` (24h / 7d / 14d windows, MSCHAP vs EAP-TLS, unique users & MACs, 7-day daily table, busiest locations, degraded IPs, recent failures with RADIUS replies & log links)
    - `_locations_health_tab.html.erb` (IP status breakdown, locations without IPs, pending/inactive/unused IPs)
    - `_team_governance_tab.html.erb` (MOU status, 2-admin requirement, service email, CBA status, role counts, pending invites, dormant admins)
    - `_certificates_tab.html.erb` (certificate health summary & soonest-expiry table when CBA is enabled)
    - `_quick_actions_tab.html.erb` (role-scoped action buttons + London/Dublin RADIUS server IPs)
    - `_diagnostics.html.erb` (Admin DB vs Read Replica timings & dataset summary)
- **Styles & Tests**:
  - `app/assets/stylesheets/components/dashboard.scss`
  - `spec/models/dashboard/role_context_spec.rb`
  - `spec/models/dashboard/organisation_metrics_spec.rb`
  - `spec/features/dashboard/view_network_admin_dashboard_spec.rb`

---

## 3. Candidate Metrics & Ideas for Next Iterations

All items in sections 3.1–3.4 use columns and tables **already present** in GovWifi Admin (`db/schema.rb` and `rr_govwifi.sessions`).

### 3.1 Authentication & Troubleshooting Signals (`rr_govwifi.sessions`)

Available columns on `sessions`: `start`, `stop`, `siteIP`, `username`, `cert_name`, `mac`, `ap`, `building_identifier`, `success`, `task_id`, `authentication_reply`, `cert_serial`, `cert_issuer`, `cert_subject`, `eap_type`, `ssl_username`.

- **Week-over-week trends (7d vs prior 7d)**:
  - We already scan a 14-day window; splitting days 1–7 vs days 8–14 gives volume delta (e.g. `+14%` / `-65%`) and success-rate delta (e.g. `-4.2 pts`) at zero extra SQL cost.
- **Sudden traffic drop ("gone quiet") detector**:
  - Flag IPs or locations that had steady traffic in the prior 7–14 days but `0` requests in the last 24–48 hours. Surfaces broken firewall rules, WLC changes, or shared-secret mismatches _days_ before the 10-day `inactive?` threshold.
- **Failure root-cause breakdown (`authentication_reply`)**:
  - Group failed sessions (7d) by `authentication_reply` so admins immediately see _why_ authentications fail (e.g. invalid credentials vs TLS handshake failure vs bad shared secret) instead of reading raw logs row by row.
- **Retry storms / noisy client devices (`mac`)**:
  - Surface top failing MAC addresses and concentration (e.g. _"3 devices account for 74% of all failed attempts"_). Helps admins distinguish a single misconfigured client device hammering the network from a site-wide outage.
- **Access Point insights (`ap`)**:
  - **Failing APs**: group failed attempts by `ap` to isolate a faulty or misconfigured access point within a building.
  - **Active AP count (`COUNT(DISTINCT ap)`)**: show how many distinct access points are authenticating per location/org (useful during site rollouts).
- **Peak connection hours (`HOUR(start)`)**:
  - Time-of-day distribution (UTC) over the last 7 days so network admins can schedule maintenance or RADIUS secret key rotations during low-traffic windows.
- **EAP protocol mix (`eap_type`)**:
  - Breakdown of `PEAP` / `TLS` / `TTLS` where populated, complementing the MSCHAP vs EAP-TLS split.

### 3.2 Certificate Impact & Rotation Readiness (`certificates` + `sessions`)

- **Active usage / blast radius per certificate**:
  - Cross-reference uploaded certificates with recent `sessions` (`cert_issuer` / `cert_subject` / `cert_name` / `cert_serial`) over 7d / 14d:
    - Expiring soon + active devices -> high-priority rotation warning (_"42 devices authenticated using this chain in the last 7 days"_).
    - Expired / legacy cert + `0` devices seen -> safe-to-remove signal.
- **EAP-TLS failure breakdown**:
  - Group failed certificate authentications (`username IS NULL`) by `cert_issuer` and `authentication_reply` to catch MDM / device certificate deployment issues early.

### 3.3 Location & Configuration Hygiene (Admin DB — cheap queries)

- **"Unknown" postcode locations**:
  - `Location` permits `postcode == "unknown"`. Highlighting locations with unknown postcodes encourages orgs to keep location records (and GovWifi coverage mapping) accurate.
- **Recent configuration activity**:
  - Compact feed of recently added locations, IP addresses, and certificates (`created_at` within last 14–30 days) so team members can see recent changes across their organisation.
- **Single-IP vs multi-IP locations**:
  - Optional resilience indicator for sites relying on a single egress/authenticator IP vs redundant IPs.

### 3.4 Account & Access Security Posture (Admin DB — Administrator role)

Available columns on `users` & `memberships`: `locked_at`, `failed_attempts`, `encrypted_otp_secret_key`, `last_sign_in_at`, `last_sign_in_ip`, `current_sign_in_at`, `sign_in_count`, `invitation_sent_at`, `confirmed_at`.

- **Locked team member accounts (`users.locked_at`)**:
  - Alert organisation administrators when a colleague is currently locked out.
- **2FA adoption status (`encrypted_otp_secret_key`)**:
  - Count of confirmed team members with 2FA enabled vs not yet configured.
- **Stale invitations**:
  - Highlight pending invitations older than 14 days (likely missed or expired) with a direct **Resend invite** link.
- **Current user security summary**:
  - Show the signed-in admin's own last sign-in time/IP and quick context if they belong to multiple organisations.

### 3.5 Stretch / Future Ideas (require schema addition or external fetch)

- **Live GovWifi service status indicator**:
  - Cached background/server fetch from `https://status.wifi.service.gov.uk` summary JSON to show live operational status or active incident banner inline.
- **RADIUS secret key rotation age**:
  - Add `radius_secret_key_rotated_at` to `locations` (`updated_at` also changes on address edits) to support annual/periodic key rotation policies.
- **Lightweight organisation audit log**:
  - Persist key admin events (IP added/removed, secret key rotated, certificate added/removed, MOU signed, member role changed) to power a true "Recent changes by team" feed.

---

## 4. Deferred Notes: Super Admin Dashboard (Phase 2)

Captured from initial discovery so nothing is lost when we move to the Super Admin dashboard later:

- Route candidate: `/super_admin/dashboard` (separate from the org-scoped `/dashboard`, allowing super admins who assume an organisation membership to view both platform-wide and org-level dashboards).
- Existing platform health logic already lives in `lib/use_cases/administrator/` and `lib/performance/`:
  - Total organisations, locations, IPs, and CBA adoption (`cba_enabled` vs certificates in use)
  - Rolling monthly / month-to-date growth (new orgs, new locations, end-user SMS vs email signups)
  - Governance & account health counts: orgs with no signed MOU, orgs with <2 admins, orgs with no active admins, orgs with dormant admins, orgs with no physical address for IPs, expired/expiring certs across orgs
  - Quick entry points into WiFi user search, admin search, allow list management, map view, and assume membership.

---

## 5. Next Steps When Resuming

1. Review the current Network Admin playground across the three seeded organisations and three role previews.
2. Decide which candidate metrics from Section 3 to add into the playground (and whether any current sections should be promoted, simplified, or removed).
3. Settle on the final information hierarchy for standard network admins (what belongs above the fold vs in tabs vs on dedicated pages).
4. Once the Network Admin dashboard design is locked in, decide how `HomeController#index` should route users on sign-in (including empty/onboarding orgs) before moving on to the Super Admin dashboard.
