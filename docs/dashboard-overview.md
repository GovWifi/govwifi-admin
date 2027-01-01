# Dashboard Overview

What each dashboard shows, in what order, and how it adapts to the logged-in
user's role.

## 1. Two dashboards, one pattern

Both dashboards follow the same information hierarchy:

```
Page header (title + role tag + status link)
Intro / assumed-organisation bar
At-a-glance metric tiles (2×2 "at a glance" KPIs)
Certificate-Based Authentication (CBA) board
"Needs attention" blocks (severity-ranked)
Tabbed "Explore" sections
Diagnostics footer (DB timings + dataset summary)
```

| Block        | Network admin                               | Super admin                                                                         |
| ------------ | ------------------------------------------- | ----------------------------------------------------------------------------------- |
| Header       | org name (caption) · role tag · status link | "Super admin · All organisations" caption · `Super administrator` tag · status link |
| Intro bar    | Playground role-preview bar                 | Assumed-organisation bar                                                            |
| Metric tiles | org-scoped KPIs                             | platform-wide KPIs                                                                  |
| CBA board    | org CBA board                               | platform CBA board                                                                  |
| Attention    | org-scoped, role-gated                      | platform-wide                                                                       |
| Explore tabs | 5 tabs                                      | 5 tabs                                                                              |
| Diagnostics  | admin vs session DB timings                 | admin / session / wifi-user DB timings                                              |

The dashboards are **not** a single page that changes per role. They are two
separate pages, each rendered by its own controller and metrics model:

- `GET /dashboard` → `DashboardsController#show` → `Dashboard::OrganisationMetrics`
- `GET /super_admin/dashboard` → `SuperAdmin::DashboardsController#show` →
  `SuperAdmin::DashboardMetrics`

## 2. Network admin dashboard (`/dashboard`)

Organisation-scoped and **role-aware**. Everything is filtered to the current
organisation; what the user can _change_ depends on their role.

### Layout (see `app/views/dashboards/show.html.erb`)

1. **Header** — organisation name, a role tag (colour by role), and a link to the
   GovWifi service status page.
2. **Playground banner** (`_playground_banner.html.erb`) — a "Playground" tag and a
   role switcher (Administrator / Manage locations / View only). In development, or
   for super admins, this lets you **preview** the dashboard as a different role
   via `?preview_role=`.
3. **Headline metrics** (`_headline_metrics.html.erb`) — a row of `MetricTileComponent`s
   (at-a-glance KPIs).
4. **Needs attention** (`_attention_needed.html.erb`) — the
   `AttentionListComponent`; empty → an "All clear" banner.
5. **Setup checklist** (`_setup_checklist.html.erb`) — a `govuk_task_list` that is
   prominent when incomplete and collapses into a `govuk_details` once complete.
6. **Explore tabs** (`govuk_tabs`):
   - **Activity** (`_activity_tab`) — 24h / 7d / 14d auth windows, MSCHAP vs EAP-TLS,
     unique users & MACs, 7-day daily table, busiest locations, degraded IPs, recent
     failures with RADIUS replies & log links.
   - **Locations & IPs** (`_locations_health_tab`) — IP status breakdown, locations
     without IPs, pending / inactive / unused IPs.
   - **Team & governance** (`_team_governance_tab`) — MOU status, 2-admin
     requirement, service email, CBA status, role counts, pending invites, dormant
     admins.
   - **Certificates** (`_certificates_tab`) — certificate health summary and the
     soonest-expiry table when CBA is enabled.
   - **Quick actions & servers** (`_quick_actions_tab`) — role-scoped action buttons
     and the London / Dublin RADIUS server IPs.
7. **Diagnostics** (`_diagnostics.html.erb`) — Admin DB vs Read Replica query
   timings and a dataset summary.

### Roles (`Dashboard::RoleContext`)

`RoleContext` decides what the user can see and do. It supports three roles and a
development/super-admin **role preview** (`?preview_role=`):

| Role             | Label            | Can                                                        |
| ---------------- | ---------------- | ---------------------------------------------------------- |
| Administrator    | Administrator    | everything (locations, IPs, certificates, team, MOU, logs) |
| Manage locations | Manage locations | locations, IPs, certificates, view team & logs             |
| View only        | View only        | read-only view of locations, IPs, team, logs               |

Key methods: `actual_role`, `effective_role` (actual or previewed),
`can_manage_locations?`, `can_manage_team?`, `can_manage_certificates?`,
`can_manage_mou?`, `view_only?`, `previewing?`. Note `can_manage_certificates?`
also requires the organisation to have CBA enabled.

**Playground orgs** (seeded for testing, via `dashboard:seed_playground`):

| Org                                          | State                                                                                                                                                                                                       |
| -------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **UKTI Education**                           | active org with mixed alerts: unsigned MOU, CBA enabled (valid / expiring / expired / pending), a degraded IP, pending 6am IP, inactive/unused IPs, locations with 0 IPs, pending invites, a dormant admin. |
| **Accelerated Access Review**                | healthy steady-state: signed MOU, 2+ active admins, active traffic, "All clear", CBA disabled.                                                                                                              |
| **Academy for Social Justice Commissioning** | empty onboarding: 0 locations/IPs, full setup checklist.                                                                                                                                                    |

Switch between them with the playground org switcher to see different states and role previews.

**Known test caveats:** see [`DASHBOARD_INDEX.md`](DASHBOARD_INDEX.md#known-test-caveats).

## 3. Super admin dashboard (`/super_admin/dashboard`)

Platform-wide: health, growth, governance, and operations across **all**
organisations. No role preview — it always shows the whole platform.

### Layout (see `app/views/super_admin/dashboards/show.html.erb`)

1. **Header** — "Super admin · All organisations" caption, `Super administrator` tag,
   service-status link.
2. **Assumed-organisation bar** (new in this branch) — a `dashboard-assumed-organisation-bar`
   showing the platform-wide org count and which org the super admin has assumed
   membership of, with a link to view that org's dashboard. Styled identically to
   the network admin's playground bar (shared `.dashboard-info-bar` placeholder).
3. **Headline metrics** (`_headline_metrics.html.erb`) — platform KPI tiles,
   including the "End-user WiFi accounts" tile.
4. **Needs attention** (`_attention_needed.html.erb`) — platform-wide, more granular
   than the network admin version (expired/expiring/orphaned certs, MOU, admins,
   degraded IPs, data-quality issues).
5. **Explore tabs** (`govuk_tabs`):
   - **Organisation hygiene** (`_organisation_hygiene_tab`) — MOU status, admin
     minimums, dormant admins, onboarding stalled, physical address, per-organisation
     counts.
   - **Activity** (`_activity_tab`) — unique users/devices (MSCHAP vs MAC), MSCHAP
     vs CBA auth shares, per-IP traffic status.
   - **Locations & IPs** (`_locations_ips_tab`) — IP/traffic/location health.
   - **Certificates** (`_certificates_tab`) — CBA-enabled orgs, total uploaded,
     valid / expiring / expired / not-yet-valid / orphaned, per-org tables.
   - **Growth & admin** (`_growth_admin_tab`) — total organisations / locations /
     IPs / WiFi users, month-to-date growth, admin-account management, and per-IP
     30-day growth tags.
6. **Diagnostics** (`_diagnostics.html.erb`) — Admin DB / Session DB / WiFi-user DB
   timings and a dataset scope summary.

## 4. How a page is assembled

Both `show.html.erb` files render in this order:

```
header → intro bar → headline_metrics → attention_needed → [setup_checklist (network only)]
  → explore tabs (govuk_tabs → *tab partials) → diagnostics
```

Every section receives `metrics:` (and `role_context:` / `attention_items:` where
relevant). The views are **presentation-only**: they read pre-computed attributes
from the metrics object — no metric queries run in the view.

## 5. Coding conventions (follow these)

- **Data via locals, never instance variables** in views.
- **GOV.UK ViewComponents** for reusable pieces; inside them, use `helpers.` for
  GovUK helpers. `helpers.govuk_link_to(...)` works; `helpers.govuk_tag(...)` and
  `govuk_summary_list` block APIs are unreliable inside components, so the CBA
  component uses a local `render_cba_tag` helper (see
  [`dashboard-cba-board.md`](dashboard-cba-board.md)).
- **GOV.UK colours only.** Valid palette: `red, yellow, green, blue, dark-blue,
light-blue, purple, black, dark-grey, mid-grey, light-grey, white, light-purple,
bright-purple, pink, light-pink, orange, brown, light-green, turquoise`.
  **Invalid:** `dark-green`, `dark-orange`, `light-orange`, `light-red`.
- **Reusable SCSS** via shared placeholders (e.g. `%dashboard-info-bar`) so blocks
  stay visually identical without duplicating rules.
- **`declaration-no-important`** in `dashboard.scss` needs a
  `// stylelint-disable` comment (the tabs-wrapper block uses it).
- **Zeitwerk:** keep controllers under the `SuperAdmin::` namespace to avoid
  autoload conflicts.
- **Lint-clean:** rubocop, erb_lint, stylelint, and prettier must all pass.
