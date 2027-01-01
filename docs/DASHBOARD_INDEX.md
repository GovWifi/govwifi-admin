# Dashboards — Documentation Index

The GovWifi Admin **dashboards** are the two main landing pages a signed-in user
sees:

| Dashboard         | URL                      | Scope                      | Who                                                                |
| ----------------- | ------------------------ | -------------------------- | ------------------------------------------------------------------ |
| **Network Admin** | `/dashboard`             | one organisation           | organisation admins (Administrator / Manage locations / View only) |
| **Super Admin**   | `/super_admin/dashboard` | the whole GovWifi platform | super admins                                                       |

Both share the same layout pattern, GOV.UK Design System styling, and
"at-a-glance metrics + needs-attention blocks + tabbed explore sections" model.
They differ in **scope** (one org vs. all of GovWifi) and in the **metrics model**
that computes the numbers.

> **Start here.** Read the sections below in order. If you only need one topic,
> jump straight to it.

## Contents

| Doc                                                                      | Covers                                                                                                                                                   |
| ------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [`dashboard-overview.md`](dashboard-overview.md)                         | What each dashboard shows: layout, above-the-fold blocks, tabs/sections, role context & playground, navigation.                                          |
| [`dashboard-architecture.md`](dashboard-architecture.md)                 | How a page is built: controller → metrics model → view, the reusable ViewComponents, the helpers, the shared SCSS, and the coding conventions to follow. |
| [`dashboard-metrics-data-sources.md`](dashboard-metrics-data-sources.md) | The three databases, which models query which, how the two metrics models scope their queries, and the query strategy.                                   |
| [`dashboard-metrics-data-recency.md`](dashboard-metrics-data-recency.md) | How "fresh" the numbers are, and what bounds their currency.                                                                                             |
| [`dashboard-cba-board.md`](dashboard-cba-board.md)                       | The Certificate-Based Authentication (CBA) board: the component, certificate statuses, badge colours, and the role-gated "Manage certificates" link.     |
| [`dashboard-attention-items.md`](dashboard-attention-items.md)           | The "Needs attention" blocks: how items are built, severity levels, tag colours, action links, and the "all clear" state.                                |
| [`dashboard-styling-design.md`](dashboard-styling-design.md)             | GOV.UK Design System adherence, the valid colour palette, the `dashboard.scss` class inventory, and the styling conventions.                             |
| [`dashboard-future-ideas.md`](dashboard-future-ideas.md)                 | Candidate metrics and features for evolving/improving the dashboards.                                                                                    |

## Local development

The app container is ephemeral and **stops after `make test` / `make lint`**. For
iterative work, start it explicitly:

```bash
make serve-no2fa          # http://localhost:8080, 2FA bypassed
```

MySQL services are reached via env vars **inside the app container** (the Makefile
does not export them):

```bash
docker exec govwifi-admin-app-1 env DB_HOST=db DB_USER=root DB_PASS=root RACK_ENV=test <cmd>
```

- DB service name is `db` (container `govwifi-admin-db-1`, MySQL 8.4).
- Reset the test DB before a full run:
  `docker exec govwifi-admin-app-1 env DB_HOST=db DB_USER=root DB_PASS=root RACK_ENV=test bin/rails db:prepare`

**Known test caveats:** the full suite (1443 examples) can show ~29 pre-existing
failures that are **unrelated to the dashboards** — they are seed-data issues
(2FA not configured, MOU unsigned for the demo org, invite/registration
acceptance state, specific smoke-test site ids). All dashboard-related specs pass.
If you get a clean `1443 examples, 0 failures`, the test DB has the expected seed
state. See [`dashboard-overview.md`](dashboard-overview.md#known-test-caveats).

## Superseded docs

These were the earlier, more fragmented docs. Their content is now consolidated
into the canonical set above; keep them only if you have a specific reason:

- `HANDOVER_NOTES.md` — a Pi-agent session handover. Its operational notes (run
  locally, pre-existing failures, conventions) are now in the docs above.
- `network-admin-dashboard.md` — the original network-admin build notes. Its
  "candidate metrics / future ideas" are now in `dashboard-future-ideas.md`.
