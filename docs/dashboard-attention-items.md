# "Needs attention" blocks

The severity-ranked "Needs attention" blocks that appear above the explore tabs on
both dashboards. They surface the things that most need a human's attention, with a
direct action link where possible.

## 1. Rendering

- **Empty** → an "All clear" banner (`.dashboard-all-clear`, green left border).
- **Non-empty** → a `govuk-list` of `.dashboard-attention-list__item`s, each with a
  status tag, a bold title, a grey detail line, and (optionally) an action link.

The list is rendered by `AttentionListComponent`, which receives an array of item
hashes. Each hash:

| Key           | Meaning                                                           |
| ------------- | ----------------------------------------------------------------- |
| `severity`    | `:urgent`, `:warning`, or `:info` → drives the left-border colour |
| `tag_text`    | label for the status tag (e.g. "Urgent", "Expiring soon")         |
| `tag_colour`  | GOV.UK colour for the tag                                         |
| `title`       | the item's title (bold)                                           |
| `detail`      | supporting text (grey, smaller)                                   |
| `action_text` | action link label (optional)                                      |
| `action_href` | action link target (optional)                                     |

`severity` maps to a left-border colour: urgent → red, warning → orange, info →
blue.

## 2. Network admin items (`DashboardsHelper#dashboard_attention_items`)

Built by private `add_*_attention_item` methods, each returning early when there is
nothing to report:

| Item                          | Trigger                                           | Severity | Action                   |
| ----------------------------- | ------------------------------------------------- | -------- | ------------------------ |
| MOU not signed                | `metrics.mou_resign_required?`                    | urgent   | Sign the MOU             |
| Fewer than 2 confirmed admins | `!meets_confirmed_admin_minimum?`                 | urgent   | Invite a team member     |
| Expired certificates          | `cba_enabled? && expired.any?`                    | urgent   | Manage certificates      |
| Expiring soon                 | `cba_enabled? && expiring_soon.any?`              | warning  | Review certificates      |
| Orphaned intermediates        | `!orphaned_certificates.empty?`                   | warning  | Review certificates      |
| Degraded IPs                  | `degraded_ips_7d.any?`                            | warning  | Inspect failure logs     |
| Locations without IPs         | `locations_without_ips.any?`                      | warning  | Add IPs                  |
| Inactive / unused IPs         | `inactive_ips + unused_ips > 0`                   | info     | Review locations and IPs |
| Pending IPs                   | `pending_activation_ips.any?`                     | info     | View locations           |
| Pending invites               | `can_manage_team? && pending_memberships.any?`    | info     | Manage team members      |
| Dormant admins                | `can_manage_team? && dormant_administrators.any?` | info     | Review team members      |

These are **org-scoped and role-gated**: certificate and team items only appear when
the current role can act on them (`can_manage_certificates?`, `can_manage_team?`).

## 3. Super admin items (`SuperAdmin::DashboardsHelper#super_admin_attention_items`)

The platform-wide version is more granular — it reports counts **across the whole
platform** rather than for one org:

| Item                            | Trigger                                         | Severity |
| ------------------------------- | ----------------------------------------------- | -------- |
| Expired certificates (platform) | `expired_certificates.any?`                     | urgent   |
| No signed MOU                   | `organisations_with_no_signed_mou.any?`         | urgent   |
| Fewer than 2 admins             | `organisations_with_fewer_than_two_admins.any?` | urgent   |
| MOU outdated / re-sign          | `organisations_with_outdated_mou.any?`          | warning  |
| Degraded IPs                    | `degraded_ips_7d.any?`                          | warning  |
| Expiring soon                   | `expiring_soon_certificates.any?`               | warning  |
| Orphaned intermediates          | `orphaned_certificates.any?`                    | warning  |
| Orgs with IPs but no traffic    | `organisations_with_ips_but_no_traffic.any?`    | warning  |
| Missing physical address        | `organisations_with_no_physical_address.any?`   | warning  |
| Stale IPs                       | `inactive_ips + unused_ips > 0`                 | info     |
| Dormant admins                  | `organisations_with_dormant_admins.any?`        | info     |

Super admin item links point to `#certificates`, `#organisation-hygiene`,
`#locations-ips` (in-page anchors) or the super admin organisation/location pages.

## 4. Severity levels

| Severity | Left border | Tag colour   |
| -------- | ----------- | ------------ |
| urgent   | red         | red / orange |
| warning  | orange      | orange       |
| info     | blue        | blue / grey  |

## 5. Files

- `app/components/dashboard/attention_list_component.{rb,html.erb}` — rendering.
- `app/helpers/dashboards_helper.rb` — `dashboard_attention_items` + `add_*` methods.
- `app/helpers/super_admin/dashboards_helper.rb` — `super_admin_attention_items` + `add_*` methods.
- `app/assets/stylesheets/components/dashboard.scss` — `.dashboard-attention-list*`.
