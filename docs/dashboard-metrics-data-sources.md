# Dashboard Metrics — Data Sources & Query Architecture

Branch: `feature/dashboard`

**Purpose:** explain which databases feed the dashboard metrics, how the two
metrics models scope their queries, and why session/auth reads go to the read
replica. Reference for reviewing or changing the metrics layer.

---

## 1. Three databases

The dashboards read from three MySQL databases, each reached through a named
connection in `config/database.yml`:

| Database       | Connection name                         | Purpose                    | Models (primary AR)                                                                                                                           |
| -------------- | --------------------------------------- | -------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- |
| `db`           | default (`:host` / `DB_HOST` …)         | organisational data        | `Organisation`, `Location`, `Ip`, `User`, `Membership`, `Mou`, `Nomination`, `Certificate`, `AuthorisedEmailDomain`, `CustomOrganisationName` |
| `rr_db`        | `READ_REPLICA_DB` via `ReadReplicaBase` | **session / auth traffic** | `Session` (`class Session < ReadReplicaBase`)                                                                                                 |
| `wifi_user_db` | `wifi_user` (`USER_DB_HOST` …)          | end-user WiFi accounts     | `WifiUser`, `WifiUserSignups`                                                                                                                 |

`ReadReplicaBase` (an abstract `ApplicationRecord`) simply does
`establish_connection READ_REPLICA_DB`. Only `Session` uses it — everything else
queries the primary `db`. This is the reason all session/auth queries are
offloaded from the write path.

## 2. Two metrics models — one per dashboard

Metrics are computed in **model** classes at `initialize` time, not in the views.
The controller builds the object and passes it to the view; the views only render.

| Model                            | Used by                 | Admin data scope      | Session data scope          | WiFi user data                          |
| -------------------------------- | ----------------------- | --------------------- | --------------------------- | --------------------------------------- |
| `SuperAdmin::DashboardMetrics`   | super admin dashboard   | **all** organisations | **platform-wide** (all IPs) | **yes** (`WifiUser`, `WifiUserSignups`) |
| `Dashboard::OrganisationMetrics` | network admin dashboard | **one** organisation  | **that org's IPs only**     | **no**                                  |

### Super admin (`SuperAdmin::DashboardMetrics#initialize`)

```ruby
@organisations = Organisation.order(...).to_a
@locations     = Location.order(:address).to_a
@ips           = Ip.order(:address).to_a
@users         = User.all.to_a
@memberships   = Membership.all.to_a
@mous          = Mou.order(:created_at).to_a
@nominations   = Nomination.distinct.pluck(:organisation_id)
@certificates  = Certificate.order(:not_after).to_a

load_session_data   # Session.where(siteIP: <ALL platform IPs>)
load_wifi_user_data # WifiUser / WifiUserSignups
```

### Network admin (`Dashboard::OrganisationMetrics#initialize`)

```ruby
@locations = Location.where(organisation:).includes(:ips).order(:address).to_a
@ips       = @locations.flat_map(&:ips)
@memberships = organisation.memberships.includes(:user).to_a
@mous       = organisation.mous.order(:created_at).to_a
@certificates = cba_enabled? ? Certificate.where(organisation:).to_a : []

load_session_data   # Session.where(siteIP: <this org's IPs only>)
# no load_wifi_user_data — no "End-user WiFi accounts" tile on this board
```

The same `Session` table feeds both dashboards; the difference is **which IPs**
are passed to `Session.where(siteIP:)`. Scoping is decided in the model, not the
view.

## 3. Query strategy

- **Dashboard-specific queries, created fresh.** Each `load_*` method runs its
  own queries and loads raw rows into instance variables; it does **not** reuse
  an existing result set.
- **Computed accessors.** The model then exposes derived values
  (`organisations_count`, `auth_summary_14d`, `wifi_user_signups_30d`, …). The
  ERB views read these attributes — no metric queries run in the view layer.
- **Per-database timing is measured.** `@timings = { admin_db_ms, session_db_ms,
wifi_user_db_ms }` (network admin omits `wifi_user_db_ms`). The dashboard
  renders these timings to show reads are hitting the replica/user DB rather than
  the primary.
- **Data structures** are `Data.define` value objects (e.g. `AuthSummary`,
  `DailyActivity`, `OrganisationSummary`, `WifiUserSignups`) with small helper
  methods (`success_rate`, `mou_current?`, …).

## 4. WiFi user signup channels (SMS vs email)

`SuperAdmin::DashboardMetrics#load_wifi_user_data` computes three counts for two
windows (30-day and month-to-date) in a **single** query using `pick(...)`:

```
d30_total, d30_email, d30_sms, mtd_total, mtd_email, mtd_sms, d7_total
```

The distinction is two axes:

- **Channel** — inferred from the `WifiUser.contact` value:
  - email → `contact LIKE '%@%'`
  - SMS → `contact LIKE '+%'`
- **Window** — from the `created_at` cutoff:
  - 30-day → `created_at >= now - GROWTH_WINDOW_DAYS` (30)
  - MTD → `created_at >= beginning_of_month`

The outer `WHERE` starts at `earliest = [cutoff_30d, cutoff_mtd].min`; the inner
`SUM(CASE WHEN …)` re-applies each window's own cutoff, so one query + SQL-side
partitioning replaces six round-trips.

## 5. Files

- `app/models/super_admin/dashboard_metrics.rb` — super admin metrics (831 lines)
- `app/models/dashboard/organisation_metrics.rb` — network admin metrics
- `app/models/read_replica_base.rb` — `establish_connection READ_REPLICA_DB`
- `config/database.yml` — the three named connections
- `lib/gateways/sessions.rb` — session search gateway (read replica)
- `app/components/dashboard/cba_health_component.rb` / `.html.erb` — CBA board
- `app/views/super_admin/dashboards/_headline_metrics.html.erb` — "End-user WiFi accounts" tile
