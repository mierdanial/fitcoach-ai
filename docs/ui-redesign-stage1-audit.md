# FitCoach AI: UI/UX audit and proposed design system (Stage 1)

Status: **proposal, awaiting approval**. No application code has been changed.

Method: I read the Flutter code (`mobile/lib`, ~23,000 lines, 30 screens) and rendered the real screens with real fonts at phone (390×844) and desktop (1440×900) sizes, using the test harness and realistic data. The screens checked were the gym owner dashboard, clients, schedule, training, drawer, client home and progress, the trainer's client-progress view, billing and plans.

---

## 1. What the product is today

| Area | Implementation |
|---|---|
| Platform | **Flutter Android app** (`mobile/`). There is no web or desktop target, so the "web SaaS" layout in the brief must be built as an adaptive layout inside the Flutter app. |
| Styling | Material 3, one theme file (`core/theme/app_theme.dart`): dark navy palette, Roboto, colour tokens in `FitCoachColors`. |
| Shared components | `FcCard` (108 uses), `FcHeading` (67), `FcPrimaryButton` (42), `PlatformPage`, `PlatformMessage` (38), `StatusPill` (33), `FcBackground`, `FcIconTile`, `FcProgressRing`. |
| Charts | `fl_chart` in personal progress and client-progress screens. |
| Two shells | `AppShell`: the personal AI-coach app, also used as the **client** home. `BusinessShell`: trainers, gym owners and managers. Platform features reach clients only through the drawer. |

The token foundation is good: almost every colour already comes from `FitCoachColors`, and only 8 raw colour values exist outside the theme. A palette change can therefore be made mostly in one place.

---

## 2. Audit findings

### 2.1 Navigation (highest impact)
1. **Desktop and tablet use the phone layout.** On a wide screen the bottom navigation bar stretches across the full width with six icons. Gym admins see only the selected label (`onlyShowSelected`), so the other five are unlabelled icons, and the Clients and Team icons look almost the same. There is no sidebar.
2. **Two navigation systems for one product.** Clients use the personal app's bottom bar (Home, Workouts, Coach, Progress, Profile). Their coaching features (trainer, appointments, sessions, progress from the trainer) are hidden in the drawer as "My coaching", "My appointments", "My training" and "My progress".
3. **The drawer is a catch-all.** It mixes workspace switching, billing, invitations, "My coaching" (also shown to gym owners), personal training and sign-out, with no grouping by purpose.
4. **No page titles or breadcrumbs inside the business shell.** The app bar always shows the workspace name, so the current section is shown only by the highlighted tab. Pushed pages are inconsistent: some show the logo and title, the client-progress page shows only a name, and "Plans" and "Billing" pages opened as a root have no back button.
5. **The "Workspace" tab uses a "tune" icon**, which reads as filters rather than settings.

### 2.2 Visual consistency
6. **Dark-only, low-contrast palette.** Muted blue (#8DAEDB) is the only accent, so primary actions, links, active states and chart bars all look alike. Warning amber and success green are pastel and low in saturation, so status is easy to miss.
7. **Mixed brand colours.** The logo is orange (#FF5A36), the UI accent is pale blue, and charts use teal. Nothing ties them together.
8. **Two primary button styles.** `FcPrimaryButton` (52 px, custom shadow and border, trailing arrow; 42 uses) and themed `FilledButton` (33 uses) appear side by side, sometimes on the same screen (Billing).
9. **12 different corner radii** (3, 4, 5, 6, 8, 10, 12, 14, 16, 17, 22, 99) and **15 different `EdgeInsets.all` paddings** (2 to 40).
10. **22 inline font sizes across 17 distinct values** (10 to 42) bypass the type scale. Section headings vary between 16 px w600 (`FcHeading`) and 20 px w700.
11. **Three content widths:** 720 px (`PlatformPage`), 900 px (business shell) and 820/500/440/360 px on individual screens. Moving from a tab to a pushed page visibly changes the column width.
12. **Cards inside cards.** Dashboard sections are large rounded cards containing more cards and pills. At 1440 px the 900 px column leaves about 270 px empty on each side.

### 2.3 Dashboards
13. **The gym owner dashboard is a counter list.** It shows 6 equal metric tiles (two zeros among them) in a 4-column grid, leaving an orphan row of 2. It has no trends, no chart and no revenue. The useful "needs attention" card is visually weaker than the counters.
14. **The trainer dashboard has no week view.** "Today" is a plain list, while the schedule tab's week view is a long column of "No sessions" rows (7 empty headings on a phone).
15. **There is no client dashboard.** A client's home is the personal AI app (weekly ring, plan, quick stats). Their assigned trainer, next appointment, goals and measurements are each one drawer tap away.
16. **The platform-admin dashboard** (built in Phase 5) is a grid of equal tiles with no MRR trend or plan-distribution chart.

### 2.4 Data and lists
17. **No real tables.** The client directory uses large cards (about 95 px per client) with no **search, filter, sort or pagination**. With 100 to 1,000 clients (the gym plan limits) it becomes unusable. Search exists only in the exercise picker.
18. **Charts are minimal.** Sessions-per-week bars have no axis or units. Body-fat and missing values show as "–" tiles. Personal progress uses a bar row without a y-axis. There are no tooltips anywhere.
19. **Inconsistent date formats:** "Nov 30 – Dec 6 2026" (personal progress), "Mon 30 Nov" (schedule) and "1 Dec 2026" (progress). Six files each define their own month and weekday names.

### 2.5 States and feedback
20. **No loading skeletons.** There are 30 bare `CircularProgressIndicator`s, which make pages jump when data arrives.
21. Empty states are consistent (`PlatformMessage`) but **sometimes give wrong instructions**. For example, gym-owner Training says "tap New session", but owners have no New session button.
22. Success and error feedback uses snackbars everywhere (37). This is fine, but there is no consistent success or error colour.

### 2.6 Responsiveness
23. No overflow errors were found at 320 px (tested in Phase 5). The problem is the opposite: **wide screens are never used** (no multi-column layouts, no master–detail split, no sidebar).
24. The schedule's Day/Week/Month/History segmented control fills the whole width on phones and leaves little room for the date header.

### 2.7 Brief items with no data behind them yet
The brief asks for dashboard content that the backend does not have yet. The restrictions forbid mock data and placeholders, so these cannot be shown until the data exists:

| Requested | Status |
|---|---|
| Gym: members/memberships, classes, class participation, check-ins, branches, gym's own revenue | **Not built.** These belong to Gym Business Management, the next phase. |
| Platform admin: total users, new registrations, platform activity | **Not in the API.** Needs a small read-only addition to `/admin/billing/overview` (see the decisions below). |
| Trainer: active clients, appointments, completed sessions, booking requests, activity, progression | Available from existing endpoints. |
| Client: trainer, appointments, sessions, goals, measurements, strength | Available from existing endpoints. |
| Gym: trainers, attendance (session attendance), training activity, SaaS plan usage | Available. |

---

## 3. Proposed design system

### 3.1 Colour (light theme, following the brief)
| Token | Value | Use |
|---|---|---|
| `bg` | #F8FAFC | Page background |
| `surface` | #FFFFFF | Cards, tables, dialogs |
| `surfaceMuted` | #F1F5F9 | Table header, hover, inputs (disabled) |
| `sidebar` | #172033 | Sidebar (desktop and tablet), phone app-bar accent |
| `sidebarText` / `sidebarMuted` | #E2E8F0 / #94A3B8 | Sidebar labels |
| `primary` | #2563EB (hover #1D4ED8, tint #EFF6FF) | Primary buttons, links, active navigation, main chart series |
| `secondary` | #0D9488 (tint #F0FDFA) | Second chart series, positive progress |
| `text` | #172033 | Headings and body |
| `textMuted` | #64748B | Secondary text, labels |
| `border` | #E2E8F0 | Card and table borders, dividers |
| `success` | #16A34A on #F0FDF4 | Paid, active, completed, attended |
| `warning` | #D97706 on #FFFBEB | Trial ending, past due, near limit |
| `error` | #DC2626 on #FEF2F2 | Failed, suspended, no-show, destructive |
| `pending` | #7C3AED on #F5F3FF | Requested, awaiting confirmation |
| `info` | #0284C7 on #F0F9FF | Neutral notices, test mode |

- The orange logo stays as the brand mark only (logo tile and favicon). It is not used as a UI accent.
- No gradients except the logo.
- Status colours are always used as a pair: text colour on a tinted background, as a badge.
- All body text combinations meet WCAG AA contrast (4.5:1 or higher). Examples: #64748B on #FFFFFF is 4.8:1, and #2563EB on #FFFFFF is 5.2:1.

### 3.2 Typography
**Inter**, bundled as font files in `assets/fonts` (Regular, Medium, SemiBold, Bold; about 1.2 MB). This needs no new package. Tabular figures are used for numbers.

| Role | Size / weight / line height |
|---|---|
| Page title | 24 / 700 / 32 (phone 22) |
| Section heading | 18 / 600 / 26 |
| Card heading | 15 / 600 / 22 |
| Body | 14 / 400 / 22 |
| Label (forms, table headers) | 13 / 500 / 18 |
| Caption | 12 / 400 / 16, muted |
| Statistic | 28 / 700 / 34, tabular |
| Small stat or badge | 12 / 600 |

Inline `fontSize:` values are removed in favour of these roles.

### 3.3 Spacing, shape and elevation
- **Spacing scale (4-pt):** 4, 8, 12, 16, 24, 32, 48. Nothing else is used.
- **Page padding:** 16 px on phones, 24 px on tablets, 32 px on desktop.
- **Content:** fluid up to 1280 px for dashboards and tables, and 720 px for forms and reading pages.
- **Card padding:** 16 px on phones and 20 px from tablet size up. Section gap 24 px; card gap 16 px.
- **Radius:** 6 for badges and inputs, 8 for buttons, 12 for cards and dialogs, and full (pill) for avatars only. That is 4 values in place of 12.
- **Border and shadow:** 1 px `border` on cards and tables. One shadow (`0 1px 2px rgba(15,23,42,.06)`), plus a raised shadow for menus and dialogs. No glow and no coloured shadows.

### 3.4 Components
These would live in one place (`lib/ui/`). The existing `Fc*` widgets would be re-skinned and renamed where needed, so that screens change their look without logic rewrites.

| Component | Replaces or unifies |
|---|---|
| `AppButton` (primary, secondary, ghost, destructive; sm and md; loading and disabled) | `FcPrimaryButton`, styled `FilledButton`/`OutlinedButton`/`TextButton` |
| `AppCard`, `SectionCard` (header, optional action, body) | `FcCard`, nested card patterns |
| `PageHeader` (breadcrumb, title, description, primary actions) | `FcHeading` at the top of pages, inconsistent app bars |
| `StatCard` (label, value, delta, optional sparkline) | `_MetricGrid`, billing `_Stat`, training counters |
| `StatusBadge` (semantic variants above) | `StatusPill`, ad-hoc chips |
| `DataTable` (search, filters, sortable columns, pagination; becomes a list of rows on phones) | Client, team, payment and subscription card lists |
| `FormField` set (label, help text, error, required marker) | Ad-hoc `InputDecoration`s |
| `EmptyState`, `ErrorState`, `Skeleton` (card, list and table variants) | `PlatformMessage`, bare spinners |
| `ConfirmDialog` (destructive variant) | 22 hand-written `AlertDialog`s |
| `ChartCard` (title, unit, range selector, tooltip, empty state), using `fl_chart` | Existing chart widgets |
| `AppDate` formatter (one date format: "Mon, 1 Dec 2026", "1 Dec", "09:30") | 6 local month-name lists |

### 3.5 Application layout
| Width | Navigation |
|---|---|
| Below 600 (phones) | Top app bar with the page title. A bottom bar with at most **4 labelled destinations plus "More"** for the role, and the drawer is replaced by the More sheet. |
| 600 to 1023 (tablets, foldables) | **Collapsed sidebar** (72 px icon rail with tooltips) and a top bar. |
| 1024 and up (large tablets, Chromebooks; desktop or web if a target is added later) | **Full sidebar** (248 px, collapsible to 72): logo, workspace switcher, role-based navigation groups, user card with settings and sign-out. Top bar with breadcrumbs, search (where a page has it), notifications and the profile menu. |

Role-based navigation uses the existing permission data and hides what a user cannot open:

| Role | Primary destinations |
|---|---|
| Independent trainer | Dashboard, Schedule, Clients, Training · Billing, Settings |
| Gym owner | Dashboard, Schedule, Clients, Trainers, Training · Billing, Settings |
| Gym manager | Dashboard, Schedule, Clients, Trainers, Training · Settings (Billing only if shared) |
| Gym trainer | Dashboard, Schedule, My clients, Training |
| Client | Home, Appointments, Progress, AI Coach · Workouts, Profile (one shell: coaching features become first-class, and the AI coach stays) |
| Platform admin | An extra "Platform" group: Overview, Plans, Subscriptions, Payments, Settings |

### 3.6 Dashboard structure (the same grammar for every role)
1. `PageHeader`: greeting or title, date, and the role's one primary action (for example "New appointment" or "Invite client").
2. **Attention strip**: actionable alerts only (unassigned clients, pending bookings, trial ending). It is hidden when there is nothing to show.
3. **KPI row**: 4 `StatCard`s on desktop, 2×2 on phones. Only metrics with real data, and never zero-padding tiles.
4. **Main grid** (8/4 columns on desktop, stacked on phones): a primary panel (week calendar, trend chart or activity) and a side panel (today's list, top clients, plan usage).

---

## 4. Decisions needed before implementation

1. **Light theme replaces the dark theme.** Recommended. Keeping both doubles visual QA, and the brief's palette is light.
2. **Bundle Inter** as font assets (about 1.2 MB, no new package)? Recommended.
3. **Target:** I will build the adaptive layout (bottom bar, rail and sidebar) in the existing Android app, so tablets and large screens get the sidebar. Adding a Flutter **web** target is a separate decision: the vendored Firebase packages in `third_party/` would need to be checked for web support. Recommended: not in this redesign.
4. **Gym Business Management widgets** (memberships, classes, check-ins, branches, gym revenue) are **left out** until that phase supplies the data. No placeholders. Recommended.
5. **Admin dashboard needs a small backend addition:** read-only `total_users`, `new_registrations_30d` and `recent_activity` fields on `GET /admin/billing/overview`. This adds fields and breaks nothing. May I add them?
6. **Client home:** combine the coaching features (trainer, next appointment, goals, latest measurements, recent sessions) with the existing AI-coach home in one client shell. Recommended.

---

## 5. Implementation order after approval
1. Tokens, theme, Inter and the `lib/ui/` components, with existing widgets re-skinned on top of them.
2. Adaptive app shell: sidebar, rail and bottom bar; top bar; role navigation; page headers.
3. Trainer dashboard, then gym owner and manager dashboards, then the client shell and dashboard, then the platform admin dashboard.
4. Clients, schedule, training, progress, billing and team pages moved to the shared components (tables, forms, charts, skeletons).
5. Validation: full test suite (tests updated only where labels or structure change on purpose), renders of every route at 360, 768 and 1440 px, and a check that every interactive element works.
