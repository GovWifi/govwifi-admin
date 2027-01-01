# Dashboard Architecture

How a dashboard page is built: controller → metrics model → view, the reusable
ViewComponents, the helpers, the shared SCSS, and the conventions to follow.

## 1. Request flow

```
Browser ──GET /dashboard────────────► DashboardsController#show
                                      │  @role_context = Dashboard::RoleContext.new(...)
                                      │  @metrics      = Dashboard::OrganisationMetrics.new(...)
                                      │  @attention_items = helpers.dashboard_attention_items(...)
                                      ▼
                              app/views/dashboards/show.html.erb
                                      │ renders: headline_metrics, attention_needed,
                                      │           setup_checklist, *tab partials, diagnostics
                                      ▼
                              Reusable components + helpers + dashboard.scss
```

The super admin flow is the same shape, with `SuperAdmin::DashboardsController`
and `SuperAdmin::DashboardMetrics`.

### Controllers

- `DashboardsController#show` — builds role context, metrics, and attention items,
  then renders `show.html.erb`.
- `SuperAdmin::DashboardsController#show` — `SuperAdmin::DashboardMetrics.new`,
  attention items, then `render :show`.

Controllers do **no DB work** beyond instantiating the metrics object; all data
loading happens inside the model.

## 2. Metrics models (the data layer)

Each model is a **batching aggregator**: it runs the heavy queries once in
`initialize`, stores raw data in instance variables, and exposes **computed
accessors**. The views read those accessors.

| Model                            | File                                           | Scope            |
| -------------------------------- | ---------------------------------------------- | ---------------- |
| `Dashboard::OrganisationMetrics` | `app/models/dashboard/organisation_metrics.rb` | one organisation |
| `SuperAdmin::DashboardMetrics`   | `app/models/super_admin/dashboard_metrics.rb`  | all of GovWifi   |

Common responsibilities (both models):

- **Batch Admin DB + Read Replica queries** and avoid N+1 / Bullet warnings.
- **Record per-database timings** (`timings[:admin_db_ms]`, `timings[:session_db_ms]`,
  `timings[:wifi_user_db_ms]`) — rendered in the diagnostics footer.
- **Load once, compute many.** E.g. `load_admin_data` fetches all
  organisations/locations/IPs/certificates once; `organisations_count`,
  `cba_enabled_organisations_count`, etc. are derived in memory.
- **Time windows** are anchored to `@now` (default `Time.zone.now`), captured once
  at `initialize`. See [`dashboard-metrics-data-recency.md`](dashboard-metrics-data-recency.md).
- **Value objects** (`Data.define`) for structured results: `AuthSummary`,
  `DailyActivity`, `OrganisationTraffic`, `OrganisationSummary`, `WifiUserSignups`.

See [`dashboard-metrics-data-sources.md`](dashboard-metrics-data-sources.md) for
the databases each model queries and how the two models scope their queries.

## 3. Reusable ViewComponents

| Component                | File                                                                 | Responsibility                                                                                                                        |
| ------------------------ | -------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| `MetricTileComponent`    | `app/components/dashboard/metric_tile_component.rb` / `.html.erb`    | A 2×2 "at a glance" KPI tile: label, value, optional tag, optional hint, optional action link.                                        |
| `AttentionListComponent` | `app/components/dashboard/attention_list_component.rb` / `.html.erb` | Renders a list of attention items (`{title, detail, tag_text, tag_colour, severity, action_text, action_href}`); empty → "All clear". |
| `CbaHealthComponent`     | `app/components/dashboard/cba_health_component.rb` / `.html.erb`     | The CBA board: heading, enabled-count line, per-status badges, issues/warnings inset text, optional "Manage certificates" link.       |

### Why components (and the `helpers.` caveat)

ViewComponents are the reusable building blocks. Inside a component you should use
`helpers.govuk_link_to(...)`. However, `helpers.govuk_tag(...)` and the
`govuk_summary_list` block API are **unreliable inside ViewComponents** — they
render text but drop the `govuk-tag` / `govuk-summary-list` classes. The CBA
component therefore uses a local `render_cba_tag` that emits
`content_tag(:strong, text, class: "govuk-tag govuk-tag--<colour>")` (exactly what
`GovukComponent::TagComponent` produces). Plain views (e.g. the org-hygiene tab)
can use the real `govuk_summary_list` / `govuk_tag`.

## 4. Helpers

Helpers bridge the metrics model to the views. Two helper modules:

| Helper                         | File                                           | Key methods                                                                                                                                                                                               |
| ------------------------------ | ---------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `DashboardsHelper`             | `app/helpers/dashboards_helper.rb`             | `dashboard_role_tag_colour`, `dashboard_success_rate_tag`, `dashboard_ip_status_tag`, `dashboard_certificate_status_tag`, `dashboard_logs_*_path`, `dashboard_attention_items`, `dashboard_setup_step_*`. |
| `SuperAdmin::DashboardsHelper` | `app/helpers/super_admin/dashboards_helper.rb` | `super_admin_*` equivalents, plus `super_admin_mou_status_tag` and per-cert status.                                                                                                                       |

**Attention items** are the most important helper output. Both helpers build an
array of item hashes and return them; the `AttentionListComponent` renders them.
Each item carries a `severity` (`:urgent`, `:warning`, `:info`) that drives the
left-border colour, and a `tag_colour` for the status tag. See
[`dashboard-attention-items.md`](dashboard-attention-items.md).

## 5. Shared SCSS (`components/dashboard.scss`)

All dashboard styling lives in one partial so both dashboards stay consistent.

- **Intro/info bars** — `%dashboard-info-bar` placeholder (grey bg, purple left
  border, padding, margin) extended by `.dashboard-playground-bar` (network admin)
  and `.dashboard-assumed-organisation-bar` (super admin).
- **CBA board** — `.dashboard-cba-board` (purple left border, grey bg).
- **Metric tiles** — `.dashboard-metric-tile` and sub-classes (label / value /
  hint / action).
- **Tabs** — `.dashboard-tabs-wrapper` prevents the tab list from wrapping on
  narrow screens (uses `!important`, hence the `// stylelint-disable`).
- **Attention list** — `.dashboard-attention-list` and per-severity variants
  (`--urgent` / `--warning` / `--info` via left-border colour).
- **All clear** — `.dashboard-all-clear` (green left border).

## 6. Conventions to follow

- **Data via locals, never instance variables** in views.
- **GOV.UK Design System only** — use GOV.UK colours, GOV.UK components, GOV.UK
  modifier classes (`govuk-!-margin-top-2`, etc.).
- **Reusable components** for anything rendered in both dashboards.
- **Shared SCSS placeholders** so blocks stay visually identical without
  duplicating rules.
- **Lint-clean:** rubocop, erb_lint, stylelint, and prettier must all pass
  (`make lint`).
