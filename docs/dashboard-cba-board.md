# CBA (Certificate-Based Authentication) Board

The CBA board is a first-class, prominent section on **both** dashboards. It
shows the health of the organisation's uploaded certificates and is the single
source of truth for "how healthy is our certificate setup?".

## 1. What it renders

```
Certificate-Based Authentication (CBA)            ← <h2 class="govuk-heading-m">
1 organisation has CBA enabled.                   ← pluralised headline (see §3)
[Valid] [3]                                       ← per-status badge + count chips
[Expiring soon] [1]                                (rendered only when count > 0)
[Expired] [1]                                     → red = action required
[Missing parent org] [0]                          → "—" when zero
[Pending activation] [2]
Action required — expired or orphaned certificates detected.  ← govuk-inset_text
[Manage certificates]                              ← role-gated link (network admin only)
```

- State rows render **only when the count is > 0**.
- The **all-clear** state (no issues, no warnings) renders as a green `govuk-tag`.
- **Issues** (expired / orphaned) render as a red `govuk-inset-text`.
- **Warnings** (expiring soon / pending / orphaned) render as an orange
  `govuk-inset-text`.

## 2. The component

`Dashboard::CbaHealthComponent` (`app/components/dashboard/cba_health_component.{rb,html.erb}`).

### Params

| Param              | Default                      | Meaning                                                                |
| ------------------ | ---------------------------- | ---------------------------------------------------------------------- |
| `metrics:`         | —                            | the metrics object                                                     |
| `link_text:`       | `"Review CBA organisations"` | link label                                                             |
| `link_href:`       | `nil`                        | link target; set for the network admin "Manage certificates" link      |
| `link_no_visited:` | `false`                      | use `no_visited_state` on the link                                     |
| `heading_id:`      | `nil`                        | `id` on the `<h2>` (for `aria-labelledby`)                             |
| `label:`           | `"organisations"`            | label for pluralisation ("1 organisation has…")                        |
| `show_count:`      | `true`                       | suppress the count line (used by the network admin's single-org board) |

### Key logic

- **`enabled_count`** handles two metric shapes:
  - if `metrics` responds to `cba_enabled?` → `1` if enabled else `0` (single org).
  - else → `metrics.cba_enabled_organisations_count` (platform).
- **`any_issues?`** = expired OR orphaned. **`any_warnings?`** = expiring-soon OR
  pending OR orphaned.
- **`chip_count_label(count)`** renders `—` instead of `0` when there are no chips.
- The link renders **only when `link_href` and `link_text` are both present** — so
  the super admin board (no link) omits it, while the network admin board shows the
  role-gated "Manage certificates" link.

## 3. Pluralisation & the count line

```erb
<%= @show_count ? pluralize(enabled_count, @label) : @label %>
<%= enabled_count == 1 ? "has" : "have" %> CBA enabled.
```

- Super admin: `label: "organisation"`, `show_count: true` →
  `"1 organisation has CBA enabled."`.
- Network admin: `label: "Your organisation"`, `show_count: false` →
  `"Your organisation has CBA enabled."` (count suppressed).

## 4. Badge statuses & colours

Each uploaded certificate is classified by `Dashboard::OrganisationMetrics` /
`SuperAdmin::DashboardMetrics` and rendered as a coloured `govuk-tag`:

| Status             | Colour | Meaning                                         |
| ------------------ | ------ | ----------------------------------------------- |
| Valid              | green  | in force                                        |
| Expiring soon      | orange | within 30 days                                  |
| Expiring urgent    | red    | within 14 days                                  |
| Expired            | red    | past not_after                                  |
| Not yet valid      | yellow | created today, active tomorrow (6am)            |
| Missing parent     | orange | intermediate cert without its issuing parent CA |
| Pending activation | blue   | scheduled to activate at 6am                    |

The per-cert status tag logic lives in the helpers
(`dashboard_certificate_status_tag` / `super_admin_certificate_status_tag`) and
mirrors the certificate columns in `db/schema.rb` (`expired?`, `not_yet_valid?`,
`nearly_expired?`, `certificate_has_parent?`, `created_at&.today?`).

## 5. The "Manage certificates" link (network admin only)

On the **network admin** board, the link is role-gated: it points to
`certificates_path` only when `role_context.can_manage_certificates?` (which also
requires CBA to be enabled for the org); otherwise the link is omitted. The super
admin board has no link (it shows counts across the platform).

## 6. Files

- `app/components/dashboard/cba_health_component.{rb,html.erb}` — the board.
- `app/models/dashboard/organisation_metrics.rb` /
  `app/models/super_admin/dashboard_metrics.rb` — certificate classification.
- `app/helpers/dashboards_helper.rb` / `app/helpers/super_admin/dashboards_helper.rb`
  — per-cert status tags.
- `app/assets/stylesheets/components/dashboard.scss` — `.dashboard-cba-board`.
- `spec/components/dashboard/cba_health_component_spec.rb` — component spec.
