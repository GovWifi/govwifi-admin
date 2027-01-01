# Dashboard Metrics — Data Recency & Freshness

Branch: `feature/dashboard`

**Purpose:** explain how "fresh" the dashboard metric numbers are, and what
bounds their currency. Reference when a user asks "why isn't my latest session
showing up?" or when considering caching the metrics.

---

## 1. Short answer

- **App level:** a page reload produces the freshest data the app can compute.
- **Data level:** the _actual_ currency of session-derived numbers is bounded by
  the logging pipeline + read-replica replication lag (typically seconds to ~a
  minute), not by the app.

## 2. Why the app is as fresh as it can be

- The metrics object is built **fresh on every request** — no caching anywhere:
  - `SuperAdmin::DashboardMetrics.new` (`SuperAdmin::DashboardsController`)
  - `Dashboard::OrganisationMetrics.new(...)` (`DashboardsController`)
- `@now = Time.zone.now` (default) is captured once at `initialize`, and every
  time-windowed query is anchored to that instant.
- No memoization, no cache store, no `fetch` — `load_*` runs its queries against
  `@now` on each request.
- The controller does **not** cache `@metrics`.

So two reloads a few seconds apart differ only if new data has entered the
pipeline in between.

## 3. What bounds real-world freshness

The `sessions` table lives on the **read replica** and is populated
**asynchronously**:

```
FreeRADIUS → govwifi-logging-api (writes primary) → replicates → read replica (rr_db) → admin app
```

A session must first be written by the logging-api and replicated before any
time-windowed metric can see it. Real-world latency is usually **seconds to ~a
minute**.

| Metric type                                                               | Freshness                                         |
| ------------------------------------------------------------------------- | ------------------------------------------------- |
| **Pure counts** (organisations, locations, IPs, certificates, WiFi users) | Near-real-time — row counts of existing records   |
| **24h / 7-day auth aggregates, daily activity**                           | Bounded by session pipeline + replica lag         |
| **30-day growth** (organisations/locations/IPs/WiFi users added)          | Same — depends on `created_at` rows having landed |

## 4. Practical implications

- Seeing a session that just happened not appear in the 24h/7d/30d figures is
  **pipeline lag**, not stale app logic.
- Do **not** add request-level caching of the metrics object — it would make the
  app stale without buying anything, because the pipeline is the bottleneck.
- If you ever need tighter recency, optimise the pipeline/replication, not the
  dashboard queries.

## 5. Files

- `app/models/super_admin/dashboard_metrics.rb` — super admin metrics
- `app/models/dashboard/organisation_metrics.rb` — network admin metrics
- `app/controllers/dashboards_controller.rb` — builds `@metrics` (no caching)
- `config/database.yml` — the `READ_REPLICA_DB` connection

See `dashboard-metrics-data-sources.md` for the broader metrics architecture.
