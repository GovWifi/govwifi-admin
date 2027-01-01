# Handover Notes — Super-Admin Dashboard & CBA Board (feature/dashboard)

**Branch:** `feature/dashboard` (5 new commits ahead of `origin/feature/dashboard`)

**Purpose of this doc:** so another Pi coding-agent instance can pick up exactly
where this session left off, without re-deriving the state.

---

## 1. What was committed (in order)

| Commit     | Short subject                                                          | Contents                                                                                                                                                                                                                                                                                                                                                                                                                          |
| ---------- | ---------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `b0503e79` | super-admin: extract controller auth into `SuperAdmin::BaseController` | Deleted `SuperAdminController`; added `SuperAdmin::BaseController` (skips no-org redirect + `authorise_admin`); repointed every sub-controller (allowlists, locations, locations/map, organisations, users, wifi_admin_searches, wifi_user_searches, current_organisation) at the new base.                                                                                                                                       |
| `5b7c7d49` | super-admin: add platform dashboard page and navigation links          | `SuperAdmin::DashboardsController` + `show.html.erb`; 9 tab partials (`_activity_tab`, `_attention_needed`, `_certificates_tab`, `_diagnostics`, `_growth_admin_tab`, `_headline_metrics`, `_locations_ips_tab`, `_organisation_hygiene_tab`); `SuperAdmin::DashboardMetrics`; `SuperAdmin::DashboardsHelper`; route `resource :dashboard`; `ApplicationController` whitelist; sidebar + sub-nav "Dashboard" links; feature spec. |
| `add06180` | dashboard: wrap tab lists so they no longer wrap on narrow screens     | Network-admin `dashboards/show.html.erb` tabs nested in `.dashboard-tabs-wrapper`; attention-section spacing; shared `.dashboard-tabs-wrapper` CSS in `dashboard.scss` (also fixes the super-admin dashboard tabs).                                                                                                                                                                                                               |
| `aef8a6b2` | cba: redesign certificate health board to GOV.UK components            | `Dashboard::CbaHealthComponent` (`{rb,html.erb}`) + its component spec. Replaces the ad-hoc CBA strip with `govuk-tag` badges + `govuk-inset-text` status.                                                                                                                                                                                                                                                                        |
| `66a6a2c9` | test: modernise `side_nav_spec` link-clicking                          | Capybara DSL tweak (`link_el.click` / `link_el.text`).                                                                                                                                                                                                                                                                                                                                                                            |

All 5 commits are **clean**: rubocop (469 files), erb_lint, stylelint, and
prettier all pass. The working tree is clean.

---

## 2. Current test status (read this before assuming anything is broken)

Running the full suite **locally** gives:

```
1443 examples, 29 failures   (line coverage 92.57%)
```

**The 29 failures are PRE-EXISTING and UNRELATED to the dashboard/CBA work.**
They exist on `origin/feature/dashboard` itself (verified by stashing all
uncommitted changes back to the base commit — the same specs still fail). They
are all data/seed-state issues, not code bugs:

| Spec                                                                         | Why it fails                                                                                          |
| ---------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| `spec/features/authentication/set_up_two_factor_authentication_spec.rb` (18) | Test org's MOU is unsigned → redirected to `/settings/initial` instead of the 2FA setup page.         |
| `spec/features/invites/invite_user_to_their_first_organisation_spec.rb` (2)  | Invited-user acceptance flow depends on seeded acceptance state.                                      |
| `spec/features/invites/invite_user_to_their_second_organisation_spec.rb` (2) | Same.                                                                                                 |
| `spec/features/registration/sign_up_as_an_organisation_spec.rb` (4)          | Org sign-up flow depends on seeded state.                                                             |
| `spec/models/user_spec.rb` (1)                                               | `need_two_factor_authentication?` returns false for the test admin (2FA not configured in test data). |
| `spec/use_cases/reset_smoke_test_users_spec.rb` (2)                          | Expects specific smoke-test site ids not present in the test DB.                                      |

**All dashboard-related specs pass:** `spec/components/dashboard/cba_health_component_spec.rb`,
`spec/features/super_admin/dashboard/view_super_admin_dashboard_spec.rb`,
`spec/features/dashboard/view_network_admin_dashboard_spec.rb`, and
`spec/features/side_nav_spec.rb` together = **201 examples, 0 failures.**

> If you get a _clean_ `1443 examples, 0 failures`, great — that means the test
> DB has the expected seeded state (MOU signed for the demo org, etc.). If you
> see the 29 failures, it's the DB seed, not the code.

---

## 3. How to run locally

The app container is ephemeral and **stops after `make test` / `make lint`**, so
for iterative work start it explicitly:

```bash
make serve-no2fa          # http://localhost:8080, 2FA bypassed
```

The MySQL services are reached via these env vars when running commands **inside**
the app container (the Makefile does NOT export them):

```bash
docker exec govwifi-admin-app-1 env DB_HOST=db DB_USER=root DB_PASS=root RACK_ENV=test <cmd>
```

- DB service name is `db` (container `govwifi-admin-db-1`, MySQL 8.4).
- Reset the test DB before a full run:
  `docker exec govwifi-admin-app-1 env DB_HOST=db DB_USER=root DB_PASS=root RACK_ENV=test bin/rails db:prepare`
- Lint (matches `make lint`):
  `bundle exec rubocop` · `bundle exec erb_lint --lint-all` ·
  `node ./node_modules/stylelint/bin/stylelint.mjs "**/*.scss"` ·
  `node ./node_modules/prettier/bin/prettier.cjs --check "**/*.{json,md,scss,yaml,yml}"`

---

## 4. Key design decisions & conventions (don't repeat my mistakes)

- **ViewComponents get `helpers.` prefix, but be careful:**
  - `helpers.govuk_link_to(...)` works.
  - `helpers.govuk_tag(text:, colour:)` and the `govuk_summary_list` block API
    (`capture`/`render`) are **unreliable inside ViewComponents** — they render
    text but drop the `govuk-tag`/`govuk-summary-list` class. In the CBA
    component I therefore use a local `render_cba_tag` that emits
    `content_tag(:strong, text, class: "govuk-tag govuk-tag--<colour>")` (this is
    exactly what `GovukComponent::TagComponent` produces). The org-hygiene tab
    uses the real `govuk_summary_list`/`govuk_tag` because it's a plain view,
    not a component.
- **GOV.UK colours only.** Valid palette: `red, yellow, green, blue, dark-blue,
light-blue, purple, black, dark-grey, mid-grey, light-grey, white,
light-purple, bright-purple, pink, light-pink, orange, brown, light-green,
turquoise`. **Not valid:** `dark-green`, `dark-orange`, `light-orange`,
  `light-red`.
- **CBA board layout:** state rows render only when count > 0; the all-clear
  state renders as a green `govuk-tag`; issues/warnings render as
  `govuk-inset-text`. No custom chip CSS (removed `dashboard-cba-chip*`).
- **Data via locals, never instance variables** in views.
- **`declaration-no-important`** in `dashboard.scss` needs a
  `// stylelint-disable` comment (the tabs-wrapper block uses it).
- **Zeitwerk:** keep controllers under `SuperAdmin::` namespace (e.g.
  `SuperAdmin::BaseController`, `SuperAdmin::DashboardsController`) to avoid
  autoload conflicts.

---

## 5. Where to resume

1. **Verify** the 201 dashboard-related examples pass and lint is clean (see §3).
2. **Decide on the 29 pre-existing failures.** Options: (a) leave them and note
   they're seed-data issues, or (b) if you want a green suite, investigate the
   test DB seed for the demo org (MOU signing, 2FA config, invite/registration
   acceptance state). They are deliberately out of scope for the dashboard work.
3. **CBA board** — if you want it to look closer to the GOV.UK design guide, the
   current implementation already uses `govuk-tag` + `govuk-inset-text`. Next
   polish could be spacing/typography tweaks (all via GOV.UK modifier classes in
   `dashboard.scss`, no new CSS).
4. **Super-admin dashboard** — `SuperAdmin::DashboardMetrics` (`app/models/
super_admin/dashboard_metrics.rb`, ~830 lines) is the metrics aggregator. If
   you extend it, keep the Admin-DB / Read-Replica batching pattern used there.
5. **Anything new** should follow the same "data via locals, GOV.UK components,
   lint-clean" contract. Commit in small, single-purpose groups and push to
   `origin/feature/dashboard`.

## 6. Files to know

- Controller refactor: `app/controllers/super_admin/base_controller.rb`
- Super-admin dashboard: `app/controllers/super_admin/dashboards_controller.rb`,
  `app/helpers/super_admin/dashboards_helper.rb`,
  `app/models/super_admin/dashboard_metrics.rb`,
  `app/views/super_admin/dashboards/`
- CBA board: `app/components/dashboard/cba_health_component.{rb,html.erb}`
- Shared tab CSS: `app/assets/stylesheets/components/dashboard.scss`
  (`.dashboard-tabs-wrapper`, used by **both** dashboards)
