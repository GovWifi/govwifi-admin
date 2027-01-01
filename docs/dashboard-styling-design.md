# Dashboard Styling & Design

GOV.UK Design System adherence for the dashboards: the valid colour palette, the
SCSS class inventory, and the styling conventions.

## 1. GOV.UK colour palette

Only GOV.UK colours are used. The dashboard uses a small subset:

**Used:** `red`, `yellow`, `green`, `blue`, `orange`, `purple`, `grey`, `dark-grey`,
`mid-grey`, `light-grey`, `white`, `teal`.

**Do NOT use these** (they are not in the GOV.UK palette and will fail review):

- `dark-green`
- `dark-orange`
- `light-orange`
- `light-red`

The colour helpers encode the semantic ranges:

- **Success ≥ 95%** (success rate / MOU / CBA) → `green`.
- **Warning 80–95%** → `yellow`.
- **Failure < 80%** → `red`.
- **Role tag** → Administrator `blue`, Manage locations `teal`, View only `grey`.
- **Attention severity** → urgent `red`, warning `orange`, info `blue` (left
  border); tag colours red / orange / blue / grey.
- **Certificate status** → valid `green`, expiring-soon `orange`, expiring-urgent
  `red`, not-yet-valid `yellow`, missing-parent `orange`, pending `blue`.

## 2. SCSS class inventory

All styling is in `app/assets/stylesheets/components/dashboard.scss`, shared by both
dashboards.

### Layout

| Class                       | Purpose                                                                       |
| --------------------------- | ----------------------------------------------------------------------------- |
| `.dashboard-header`         | Page header: flex row, title + meta, wraps.                                   |
| `.dashboard-header__meta`   | Role tag + service-status link.                                               |
| `.dashboard-section-header` | Section header (flex, space-between).                                         |
| `.dashboard-tabs-wrapper`   | Hides tab-list overflow so tabs scroll on narrow screens (uses `!important`). |

### Intro / info bars

| Class                                                            | Purpose                                                                              |
| ---------------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| `%dashboard-info-bar`                                            | **Placeholder** — grey bg, purple left border, padding, margin. Shared by both bars. |
| `.dashboard-playground-bar`                                      | Network admin role-preview bar (`@extend`s the placeholder).                         |
| `.dashboard-assumed-organisation-bar`                            | Super admin assumed-org bar (`@extend`s the placeholder).                            |
| `.dashboard-playground-bar__title` / `__roles` / `__active-role` | Playground sub-structure.                                                            |

### Content blocks

| Class                                                                                                         | Purpose                                        |
| ------------------------------------------------------------------------------------------------------------- | ---------------------------------------------- |
| `.dashboard-cba-board`                                                                                        | CBA board: purple left border, grey bg.        |
| `.dashboard-metrics-grid`                                                                                     | 2×2 KPI grid (1 col on mobile, 2 from tablet). |
| `.dashboard-metric-tile` / `__label` / `__value` / `__hint` / `__action`                                      | KPI tile anatomy.                              |
| `.dashboard-all-clear`                                                                                        | "All clear" banner (green left border).        |
| `.dashboard-attention-list` / `__item` / `__item--{urgent,warning,info}` / `__body` / `__header` / `__action` | Attention blocks.                              |

> **Note:** `.dashboard-tabs-wrapper` uses `!important` declarations and therefore
> needs the `// stylelint-disable declaration-no-important` comment, which is
> already present.

## 3. Conventions

- **One SCSS partial per concern** (`components/dashboard.scss`), so both dashboards
  stay visually identical.
- **Shared placeholders** (`%dashboard-info-bar`) so blocks with identical styling
  don't duplicate rules.
- **GOV.UK modifier classes** for spacing/typography (`govuk-!-margin-top-2`,
  `govuk-!-font-weight-bold`, etc.) rather than custom spacing.
- **Lint-clean:** stylelint (including `declaration-no-important` suppression) and
  prettier must pass.
