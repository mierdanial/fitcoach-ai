# FitCoach AI — Google Stitch prompts (every screen, phone only)

How to use:
1. In Stitch, choose **Mobile** as the device.
2. Paste **Prompt 0** first. It sets the design system and app shell.
3. Then paste one screen prompt at a time, in order. Each starts with
   "Same design system" so Stitch keeps the style.
4. If Stitch drifts, repeat: "Keep exactly the same colours, type sizes,
   app bar, bottom bar and spacing as the previous screens. Phone only."

Every screen below exists in the app today and uses real data fields. Do not
add features that are not listed (no gym memberships, classes, check-ins,
branches or gym revenue).

---

## 0. Design system and app shell (paste first)

```
Design an Android phone app called "FitCoach AI", a professional fitness coaching app. Phone screens only, 390 × 844. Clean, calm, data-focused, like Linear, Stripe or Notion mobile apps. No gradients, no glassmorphism, no heavy shadows, no stock photos of people.

USERS (one shared design system, navigation differs by role):
- Gym owner / manager: runs a gym with trainers and clients
- Personal trainer (independent, or employed at a gym)
- Client: follows an AI training plan, logs workouts, books sessions with a trainer, tracks body progress
- Platform admin: FitCoach staff managing plans, subscriptions and revenue across all workspaces

VISUAL STYLE:
- Light theme. Screen background #F8FAFC. Cards #FFFFFF with 1px border #E2E8F0, radius 12px. Buttons and inputs radius 8px. Badges radius 6px.
- Primary blue #2563EB (tint #EFF6FF). Secondary teal #0D9488. Dark navy #172033 for snackbars and chart tooltips.
- Text #172033, secondary #475569, muted #64748B, borders #E2E8F0 / #CBD5E1
- Status colours as small tinted badges: success green, warning amber, danger red, info sky blue, pending violet
- Font Inter. Compact, information-dense: body 12.5–13px, captions 11px, card titles 13–15px, page titles 17–19px, stat numbers 20–22px bold with tabular figures. Buttons 34–38px tall. Inputs 40px.
- 4px spacing scale (4, 8, 10, 12, 18, 24). Screen side padding 12px.
- Dates written as "6 Dec 2026", "Sat, 6 Dec", times 24-hour "09:30". Currency "RM1,256".
- Tables become compact list rows (two lines: title, then caption and badge) with a three-dot menu on the right.
- Extra actions open bottom sheets, not side panels.

APP SHELL:
- White top app bar 48px: small logo mark + page title on the left, notification bell with count badge and a round avatar (initials) on the right. Pushed pages show a back arrow instead of the logo.
- Bottom navigation bar 56px, white, with icon + label; the selected item has a light blue pill behind the icon. Up to 5 items; when a role has more pages, show 4 items + "More".
- "More" opens a bottom sheet listing the remaining pages with icons.
- The avatar opens an account menu: name and email header, list of workspaces with a checkmark on the current one, "Invitations" with a count badge, "My personal training", "Sign out".

Show the shell only for now: the gym owner shell (bottom bar: Dashboard, Schedule, Clients, Training, More) with an empty content area, the open "More" sheet (Team, Billing, Settings), and the open account menu.
```

---

## A. Sign-in and start-up

### A1. Splash / loading
```
Same design system. Start-up screen: centred FitCoach AI logo mark, the line "Loading your training…" and a thin progress indicator. White background.
```

### A2. Sign in
```
Same design system. Sign-in screen: logo, "Welcome back" title, short subtitle, email and password fields (show/hide password icon), "Forgot password?" link, primary "Sign in" button full width, "Create account" secondary link at the bottom. Include inline validation error states under the fields. No app bar or bottom bar.
```

### A3. Create account
```
Same design system. Create account screen: display name, email, password with strength hint, confirm password, primary "Create account" button full width, link back to sign in. No bottom bar.
```

### A4. Forgot password
```
Same design system. Reset password screen (back arrow): email field, "Send reset link" button, then a success state card: "Check your inbox" with the email shown and a "Back to sign in" button.
```

### A5. Verify email
```
Same design system. Verify email screen: mail icon tile, "Verify your email" title, text explaining a link was sent to the address, buttons "I've verified — continue" (primary), "Resend email" (secondary), and "Sign out" text link. Include a small info notice after resending.
```

---

## B. Onboarding

### B1. Choose account type
```
Same design system. Onboarding screen "How will you use FitCoach?". Four stacked selectable option cards with icon, title and one-line description: "I'm training for myself" (client), "I'm a personal trainer", "I own or run a gym", "I work at a gym" (staff waiting for an invitation). Selected card has a blue border and check. Continue button pinned at the bottom.
```

### B2. Set up workspace
```
Same design system. "Set up your gym" screen (variant: "Set up your coaching business" for trainers): workspace name field with validation "Enter at least 2 characters.", short explanation of what a workspace is, primary "Create gym" button.
```

### B3. Invitations / join your gym
```
Same design system. "Join your gym" screen for invited staff and clients: list of invitation cards (gym name, "Olivia Owner invited you to join as a trainer", role badge, date), each with Decline and Accept buttons. Empty state: "No invitations yet" with text "Ask your gym owner or manager to invite the email you signed in with." and a Refresh button.
```

### B4. Choose your plan (first visit for new owners)
```
Same design system. "Choose your plan" screen shown after a gym owner creates a workspace. Monthly / Yearly segmented toggle ("2 months free" badge on yearly). Plan cards stacked vertically: plan name, price "RM199 / month", short description, limits (clients, trainers), feature checklist, "Start 14-day free trial" primary button and "Subscribe now" secondary. Highlight the recommended plan with a blue border and "Most popular" badge. Note "Prices in MYR". Avatar menu in the app bar, no back arrow, no bottom bar.
```

---

## C. Gym owner / manager

Bottom bar: Dashboard, Schedule, Clients, Training, More. "More" sheet: Team, Billing, Settings.

### C1. Owner dashboard
```
Same design system, gym owner bottom bar (Dashboard, Schedule, Clients, Training, More), Dashboard selected. Greeting "Good morning, Alex" and "Here is Iron House today." A "Needs attention" card with count badge listing rows with an icon, text and action link: "1 booking clashes with changed hours or days off — Fix" (red icon), "2 bookings to answer — Open", "3 clients without a trainer — Assign", "2 requests waiting for approval — Review". Six tappable stat cards in a 2-column grid (label, icon, big number, caption): Clients 48 (+7 in 30 days, green), Trainers 5 (1 manager), Upcoming 12 (sessions in 7 days), Bookings 2 (to answer, amber), Join requests 2 (to review), Invitations 1 (pending). Then stacked cards: "Today" (date subtitle, appointment rows: time, client, trainer, status badge, "Open schedule" link), "Recent activity" timeline (dot, text, relative day), "Trainer load" (each trainer: name, optional "1 pending" amber badge, client count, thin blue bar) and a "Client progression" link card with teal icon. Show the full scrolling page.
```

### C2. Gym client progression analytics
```
Same design system. "Client progression" page for gym owners (back arrow, no bottom bar): stat tiles in a 2-column grid (clients training in last 30 days, sessions completed, goals achieved, average sessions per client), a weekly bar chart of sessions over the last 12 weeks with axis labels, a goals summary (active / achieved / missed), and a list of trainers with their clients' activity. Owners see aggregates only, not private client notes.
```

### C3. Clients directory
```
Same design system, owner bottom bar, Clients selected. Description line "Everyone training at this gym. Tap a client to choose their trainer." with a small "Invite" primary button (person-add icon). A "Requests waiting for approval (1)" card: avatar, client name, email, "Requested trainer: Adam Trainer", italic quoted message, Decline (outline) and Approve (primary with check) buttons. Then "48 clients · 3 without a trainer", a search field "Search by client, email or trainer", horizontally scrolling filter chips with counts "All (48)", "Without trainer (3)", "With trainer (45)". Client list rows: initials avatar, name, email, then a teal badge with the trainer name (or amber "No trainer yet") and "Joined 2 Nov 2026"; three-dot menu on the right. "1–20 of 48" with prev/next at the bottom. Also show the open row menu as a bottom sheet (View progress, Change trainer, Remove from gym in red).
```

### C4. Assign trainer sheet + invite client dialog
```
Same design system. Two overlays: (1) bottom sheet "Trainer for Dina Rahman" listing trainers as radio rows (name, email) plus "Unassign" row; (2) dialog "Invite a client": email field, note "They join unassigned; choose their trainer once they accept.", Cancel and "Send invitation" buttons, with an inline error state.
```

### C5. Remove / release confirmation
```
Same design system. Confirmation dialog "Remove Wan Client from the gym?" with explanation "They lose access to this gym and their trainer. They can only return through a new invitation or an approved request.", Cancel and red "Remove" button. Also the trainer variant "Release Rita Client?" with "Release" button.
```

### C6. Team
```
Same design system, owner bottom bar, More selected, page "Team". Description "Managers and trainers at this gym." with "Invite" button. Filter chips "All (4)", "Managers (1)", "Trainers (2)". List rows: avatar, name, email, role badge (Owner violet, Manager sky, Trainer teal), "Joined 2 Nov 2026", remove-person icon button on the right (not shown for the owner). A "Pending invitations (1)" card: mail icon, email, "Trainer · invited by Olivia Owner", "Revoke" link. Then the "Invite staff" dialog: email field, Manager / Trainer segmented control, helper text, Send invitation.
```

### C7. Schedule (owner / manager view)
```
Same design system, owner bottom bar, Schedule selected. Top controls: Day / Week / Month segmented control, then a row with previous / next arrows, the range "30 Nov – 6 Dec 2026" and a "Today" button, then a trainer filter dropdown ("All trainers"). An amber conflict banner "1 booking clashes with changed hours or days off". A "Bookings to answer" card with Accept / Decline per request. Week view as a list grouped by day ("Sat, 6 Dec"), each appointment a row with a coloured left bar by status (confirmed blue, pending amber, completed green, cancelled grey), time "09:30–10:30", client, trainer and status badge. Also show the Month view: compact month grid with dots per day and the selected day's appointments listed below.
```

### C8. Appointment details sheet
```
Same design system. Appointment bottom sheet: client name and email, trainer, date "Sat, 6 Dec", time "09:30–10:30", duration, status badge, client note, history of changes. Actions depending on status: Confirm, Decline, Reschedule, Cancel (red), Mark as no-show, "Record training" for past sessions. Also show the Reschedule sheet: horizontal date strip, free time slot chips, reason (optional) field, Send button.
```

### C9. Training (owner view)
```
Same design system, owner bottom bar, Training selected. Description "Training activity across the gym." Stat tiles in a 2-column grid: sessions this month, completed, drafts, clients trained. Date range filter chip ("Any date"). Session list rows: client, trainer, date, exercise count, status badge (Draft / Completed). Empty state: dumbbell icon, "No sessions yet", "Sessions your trainers record will appear here."
```

### C10. Billing & subscription
```
Same design system, owner bottom bar, More selected, page "Billing". Stacked cards: current plan card (plan name "Gym Starter", price "RM199 / month", status badge "Active" or "Trial — ends in 2 days", current period "1 Dec – 31 Dec 2026", next charge date, "Change plan" button and red text button "Cancel subscription"); usage card (clients 48 / 100 and trainers 5 / 10 with progress bars); payment method card; invoices list rows (invoice number, period, amount, status badge Paid / Open / Refunded, chevron); payment history list. Show an amber "Payment failed — update your payment method" banner at the top as a variant.
```

### C11. Checkout (sandbox)
```
Same design system. Checkout screen (back arrow): order summary card (plan, interval, amount, tax line, total "RM199.00"), a clearly labelled "Test mode — no real money is charged" notice, payment method choices (card, FPX online banking) as selectable rows, Pay button pinned at the bottom with loading state. Also show the success state ("Payment successful", receipt link) and failure state ("Payment failed", Try again).
```

### C12. Invoice
```
Same design system. Invoice detail page (back arrow): document-style card with seller "FitCoach AI", invoice number, issue date, status badge, billed-to name and email, line items (description, period, amount), subtotal, total, payment reference. "Download PDF" and "Share" buttons below.
```

### C13. Cancel subscription dialog + plan limit dialog
```
Same design system. (1) "Cancel subscription?" dialog explaining access continues until the period end date, optional reason field, "Keep plan" and red "Cancel subscription". (2) "Plan limit reached" dialog: "Your plan allows 100 clients. Upgrade your plan to add more." with "View plans" and "Not now" (client variant has only "OK").
```

### C14. Workspace settings
```
Same design system, owner bottom bar, More selected, page "Settings". Description "Workspace details, availability and preferences." Stacked cards: (1) workspace card — name "Iron House" with rename pencil, "Gym workspace", role badges; (2) "My availability" row with chevron (for owners who also train); (3) Time zone card with dropdown "Asia/Kuala_Lumpur"; (4) "Private trainer notes" toggle card (whether gym admins can read trainers' private notes); (5) "Client booking" card: who confirms bookings (auto-confirm vs. trainer approval) as radio options; (6) trainer code card. Also show the "Rename workspace" text dialog.
```

---

## D. Personal trainer

Bottom bar (gym trainer): Dashboard, Schedule, Clients, Training, Settings.
Independent trainers also have Billing, so: Dashboard, Schedule, Clients, Training, More (Billing, Settings).

### D1. Trainer dashboard
```
Same design system, trainer bottom bar (Dashboard, Schedule, Clients, Training, Settings), Dashboard selected. Greeting and "Trainer at Iron House" (or the business name for independent trainers). "Needs attention" card: "2 past sessions to record — Record", "1 draft session to finish — Open", "2 bookings to answer — Open", "2 client requests to review — Review". Four stat cards in a 2-column grid: My clients 12 (+1 in 30 days), Upcoming 6 (sessions in 7 days), Recorded 18 (sessions in 30 days), Bookings 2 (to answer). Then stacked: "Today" appointments, "Latest clients" (avatar, name, "Joined today"), and the client code card ("Your client code ABCD-2345", copy and share buttons, explanation that clients enter it to request you).
```

### D2. Trainer clients
```
Same design system, trainer bottom bar, Clients selected. "People you coach. Tap a client to see their progress." with Invite button. Requests waiting for approval card. Search field and client list rows (avatar, name, email, "Joined 2 Nov 2026", three-dot menu: View progress, Release client for gym trainers / Remove client for independent trainers). Empty state "No clients yet" with "Invite clients by email, or share your client code below so they can request you." and the code card.
```

### D3. Trainer schedule
```
Same design system, trainer bottom bar, Schedule selected. Day / Week / Month toggle, range row with arrows and "Today", "My availability" button. Pending booking requests card with Accept / Decline. Week list grouped by day with only this trainer's appointments; blocked days shown as hatched grey all-day rows ("25 – 26 Dec 2026 · Holiday").
```

### D4. My availability
```
Same design system. "My availability" page (back arrow, no bottom bar): weekly hours editor — each weekday row with a toggle and one or more time ranges "09:00–12:00", "+ Add hours", "Rest day" label when off. Session lengths as selectable chips (30, 45, 60, 90 min). Booking slot interval dropdown (15 / 30 / 60 min). "Days off" section: "Holidays, leave or personal time. Clients cannot book these." with list of blocked ranges and "+ Block days" button (date range picker). Save button pinned at the bottom with a "Saved" state.
```

### D5. Training sessions list
```
Same design system, trainer bottom bar, Training selected. "Record what your clients did, set by set." with "New session" button. Stat tiles in a 2-column grid. "Sessions to record (1)" card: past appointments without a training record, each with a "Record" button. Date range filter chip. "Drafts" list and "Completed" list (client, date, exercise count, status badge). Also show the "New session" bottom sheet: choose client (searchable list), date, optional link to an appointment, Start button.
```

### D6. Session editor
```
Same design system. Session editor (back arrow, no bottom bar): header with client name, date and status badge. Exercise cards: exercise name, three-dot menu, compact set rows (Set #, Reps, Weight kg, Done checkbox), "+ Add set". "+ Add exercise" button. Notes: "Notes for client" and "Private trainer notes" (lock icon). Bottom bar pinned: "Save draft" (secondary) and "Complete session" (primary). Validation state: incomplete set highlighted with "Enter reps for set 2".
```

### D7. Exercise picker
```
Same design system. Exercise picker as a tall bottom sheet: search field, horizontally scrolling category chips (Chest, Back, Legs, Shoulders, Arms, Core, Cardio), list of exercises with muscle group caption and selected checkmarks, "Add custom exercise" row opening a small dialog (name, category). "Add 2" button pinned at the bottom.
```

### D8. Session detail (read-only)
```
Same design system. Completed session detail (back arrow): client, trainer, date, duration, exercise cards with set rows, total volume, notes for client, private note visible only to the trainer (lock badge). Edit button in the app bar for the trainer. Gym-owner variant hides private notes.
```

### D9. Client progress (trainer view)
```
Same design system. Client progress page (back arrow, title "Dina Rahman", no bottom bar) with scrollable tabs Overview, Body, Strength, Goals, Photos.
Overview tab: latest weight card "80.5 kg" with "-1.5 kg since 1 Nov" (green), training consistency "3 completed training sessions in the last 30 days" with weekly bars, active goals summary, "Measurements recorded by Adam Trainer", notes list with "Add note" button (notes marked "· private" or visible to client).
```

### D10. Body tab + add measurement
```
Same design system. Client progress, Body tab: metric selector chips (Weight, Body fat %, Waist, Chest, Hips, Arms), line chart with labelled axes, unit "kg", data points, tooltip "80.5 kg · 6 Dec 2026"; measurement history rows (date, value, change, recorded by). "Add measurement" bottom sheet: date, weight, body fat %, circumference fields with units, note, Save.
```

### D11. Strength tab
```
Same design system. Client progress, Strength tab: exercise dropdown, line chart of best weight over time (kg, personal-record dots in amber), personal records list (exercise, best weight, reps, date), caption "Best saved weight for each exercise · all time".
```

### D12. Goals tab + goal sheets
```
Same design system. Client progress, Goals tab: goal cards (title, metric, start → current → target values, progress bar, target date, status badge Active / Achieved / Missed). "Add goal" bottom sheet (type, target value, unit, target date). Goal detail sheet with history and "Mark achieved" / "Archive" actions. Empty state "No goals yet".
```

### D13. Photos tab
```
Same design system. Client progress, Photos tab: 3-column photo grid grouped by date with pose labels (Front, Side, Back), select mode with "Compare 2" button, upload button. Photo details dialog (date, pose, note, Delete). "Before and after" comparison page with two photos side by side and dates. Privacy notice state "Photos need the client's consent". Empty state "No photos yet".
```

---

## E. Client

Bottom bar: Home, Workouts, AI Coach, Progress, More.
"More" sheet: Workout log, Appointments, Sessions, Body & goals, My trainers, Profile.

### E1. Client home
```
Same design system, client bottom bar (Home, Workouts, AI Coach, Progress, More), Home selected. "Hey Alex" with "Your AI coach is ready for today." and a profile shortcut button. Coaching card: teal icon, "Coached by Adam Trainer", "Iron House · since 2 Nov", divider, "Next session Sat, 6 Dec · 09:30" with "View" link, invitation row "You have 1 invitation — View". Weekly progress card: ring "50% of weekly goal", "2 / 4 days, Training days completed", 7 day bars M–S. "Your training plan" section with today's workout card (illustration, "Upper Body Strength", "2 exercises · Intermediate", "View workout" button). "Quick stats" row of 3 small cards (day streak, activities, minutes this week). "Your AI Coach" card. "Log a workout" outline button. Show the full scrolling page.
```

### E2. Profile (AI plan inputs)
```
Same design system, client bottom bar, More selected, page "Profile". "Made for you." heading, form sections in cards: About you (age, sex, height cm, weight kg), Goal (lose fat / build muscle / improve fitness / sport performance as selectable cards), Experience level segmented (Beginner / Intermediate / Advanced), Training days per week stepper, Session length, Available equipment chips, Injuries or limitations text area. "Save profile" primary button. Account card below: email, verified badge, Sign out.
```

### E3. Workouts (training plan)
```
Same design system, client bottom bar, Workouts selected. AI training plan page: plan summary card (goal, weeks, days per week, level), horizontally scrolling day chips "Day 1 … Day 4", selected day card "Upper Body Strength" with exercise list (name, sets × reps, rest, expandable cues "Move through a comfortable range."), per-exercise "Log" button, "Open workout log" primary button, "Regenerate plan" secondary button. Also show the error state card "Could not create your plan" with "Cannot reach the AI server." and Try again.
```

### E4. Log an exercise from the plan
```
Same design system. Bottom sheet "Log Bent Over Row": planned target shown (3 × 10), set rows with reps and weight kg fields, "Same as last time" chip, Save and Cancel; after saving, a "Next exercise" prompt.
```

### E5. Workout log
```
Same design system, client bottom bar, More selected, page "Workout log". Tabs "Log" and "History". Log tab: activity type segmented (Strength / Cardio / Flexibility / Recovery), exercise selector, sets, reps, weight kg (or duration and distance for cardio), date, notes, "Log Strength Session" primary button. History tab: list grouped by date (exercise or activity, details "3 × 10 · 20 kg", volume), three-dot menu to delete.
```

### E6. Progress (personal analytics)
```
Same design system, client bottom bar, Progress selected. "Your progress" with period segmented This week / This month / This year and date range "30 Nov – 6 Dec 2026". Stat cards in a 2-column grid (sessions, active minutes, total volume kg, streak). Bar chart "Each bar counts saved exercises and activities" with labelled axes. Donut "How your saved activities are split" (strength, cardio, flexibility, recovery with legend and percentages). Expandable "Lifting details" card: line chart of lifted volume with tooltip, personal bests list "Best saved weight for each exercise · all time". Also show the help bottom sheet explaining how numbers are calculated, and the empty state for no data.
```

### E7. AI Coach chat
```
Same design system, client bottom bar, AI Coach selected. Header card "A coach that knows you." with "Profile ready · Plan ready · 12 activities logged". Chat: user messages right-aligned in light blue bubbles; coach replies left-aligned on white cards labelled "FITCOACH AI", with small source chips (sport-science references) that open an evidence bottom sheet. Suggested prompt chips ("Ask your coach to review all your saved workouts", "How should I recover?"). Input bar above the bottom navigation with text field and send icon button. Also show the "thinking" loading state and an error state.
```

### E8. My appointments
```
Same design system, client bottom bar, More selected, page "Appointments". "Your trainer" card (name, email, gym). "Book a session" primary button. Upcoming appointments list (date, time, trainer, status badge, options to cancel or request a change) and Past list. Empty state with "Book a session".
```

### E9. Book a session
```
Same design system. "Book a session" page (back arrow, no bottom bar): trainer header, session length chips (45 / 60 min), horizontal date strip (next 14 days), free time slot chips grouped Morning / Afternoon / Evening, note field, button pinned at the bottom "Request Sat, 6 Dec at 09:30". Empty state "No free times" for a day. Success confirmation "Request sent — your trainer will confirm".
```

### E10. My training sessions
```
Same design system, client bottom bar, More selected, page "Sessions". "Sessions your trainer recorded": consistency summary (sessions last 30 days, weekly bars), session list (date, trainer, exercises, total volume), tap to open a read-only session detail with notes for client. Empty state "No training recorded yet".
```

### E11. Body & goals (client view)
```
Same design system, client bottom bar, More selected, page "Body & goals". Same tabs as the trainer's client progress (Overview, Body, Strength, Goals, Photos) but without trainer-only actions: "Notes from your trainer", no "Add note" button. Workspace dropdown at the top when the client trains at two places. Also show the empty state "Connect with a trainer first" — "Your measurements, goals and photos are kept with your trainer. Connect from My trainers."
```

### E12. My trainers (coaching connections)
```
Same design system, client bottom bar, More selected, page "My trainers". Trainer cards (name, email, gym or business, "since 2 Nov", Leave button with confirmation dialog). "Connect with a trainer" card: "Ask your trainer for their 8-character client code.", code field with validation "Codes have 8 letters and numbers.", optional message field, "Send request" button. Pending requests list with "Waiting for approval" badge and Cancel. Empty state "No trainer yet".
```

---

## F. Shared screens

### F1. Notifications
```
Same design system. Notifications page (opened from the bell, back arrow): list grouped Today / Earlier, each row with type icon (booking, invitation, payment, session), title, one-line body, relative time, unread blue dot; "Mark all as read" in the app bar. Empty state "Nothing new".
```

### F2. Invitations (from the account menu)
```
Same design system. Invitations page (back arrow) for an existing user: invitation cards (workspace name, role, invited by, date) with Decline and Accept. Empty state "No invitations yet".
```

### F3. My personal training (business users)
```
Same design system. A trainer or owner using their own personal AI training: the client bottom bar (Home, Workouts, AI Coach, Progress, More) and the open account menu showing an extra entry "Back to my workspace" at the top.
```

---

## G. Platform admin (FitCoach staff)

Platform admins see "Platform admin" as an extra item in the "More" sheet. The page has
scrollable tabs: Overview, Plans, Subscriptions, Payments, Settings.

### G1. Admin overview
```
Same design system. "Platform admin" page with scrollable tabs Overview, Plans, Subscriptions, Payments, Settings; Overview selected. Four stat cards in a 2-column grid: Users 120 (+14 in 30 days, green), Workspaces 9 (1 without a plan), Monthly recurring revenue RM1,256 (paying subscriptions), Annual run rate RM15,072. Then stacked cards: "Subscriptions" (9 in total · 5 trainer · 3 gym) with a stacked horizontal status bar and six small stat tiles with coloured dots (Active, On trial, Past due, Suspended, Cancelled, Expired) and a row "Cancellation rate, last 30 days (1 cancelled) 16.7%"; "Payments, last 30 days" (Collected, Successful, Failed, Pending, Refunded); "Recent activity" (icons for sign-up, new workspace, subscription change; text like "Mia Tan signed up", "Iron House started a free trial"; relative time); "By plan" list (plan, segment, paying count, total); "Billing cycle" card with a "Run billing cycle now" button.
```

### G2. Admin plans + plan editor
```
Same design system, Platform admin, Plans tab. Plan cards grouped Trainer / Gym: name, code, monthly and yearly price, active toggle, limits (clients, trainers), feature list. Plan editor as a full-screen dialog: monthly price (RM), yearly price, limit fields, feature checkboxes (Appointments, Training sessions, Basic progression, Progress photos…), active switch, Save with the note "New prices apply to new payments".
```

### G3. Admin subscriptions
```
Same design system, Platform admin, Subscriptions tab. Search field and status filter chips, then list rows: workspace, owner, plan and interval, status badge, current period end, monthly value. Row detail bottom sheet: subscription history timeline (trial started, payment succeeded, plan changed, cancelled) and admin actions: Suspend, Reactivate, Extend trial (each with confirmation).
```

### G4. Admin payments
```
Same design system, Platform admin, Payments tab. Search and filter chips, then transaction rows: date, workspace, invoice number, amount, method, status badge (Succeeded, Failed, Pending, Refunded, Partially refunded). Detail bottom sheet with provider reference and a "Refund" action (amount field, reason, confirmation).
```

### G5. Admin billing settings
```
Same design system, Platform admin, Settings tab. Form cards: Trial (enabled switch, "Trial length (days)"), Grace period (days), Payment retries (days after failure: chips 1, 3, 5), Reminders (trial and renewal days before), Retention (days before expiry), Annual pricing (months charged). Save button pinned at the bottom and a success snackbar.
```

---

## H. States to generate for key screens

```
Same design system. For the Clients page, Schedule and the Owner dashboard, show: (1) loading state using static grey skeleton blocks (no spinners), (2) empty state with an icon, title, one sentence and a primary action, (3) error state card "Could not load clients" with the error text and "Try again", (4) success snackbar (dark navy, white text) "Invitation sent." above the bottom bar.
```

```
Same design system. Show the billing banners at the top of the page content: amber "Trial ends in 2 days — Subscribe", amber "Payment failed — Update payment method", red "Workspace is read-only — Reactivate" (owners) and the trainer version "Workspace is read-only. Please contact the workspace owner." with no button. Text above, action button below it.
```

```
Same design system. Show the "Showing saved data. Cloud sync is taking longer." amber notice with a "Retry sync" action at the top of the client Home.
```

---

## I. First-time tutorials (one per role)

Each role sees a short tutorial the first time they open the app. It has two
parts: a 3–4 card welcome carousel, then coach marks (spotlight tips) that
point at real buttons on their home screen. Only real features are mentioned.

### I0. Tutorial pattern (paste first)
```
Same design system, phone only. Design a reusable first-time tutorial pattern for FitCoach AI with two parts.
PART 1 — Welcome carousel (full screen, no bottom bar): small FitCoach AI logo row at the top, "Skip" text button top right. Each card has a simple flat line illustration in a soft blue tint circle (no photos, no people's faces), a 20px title, a two-line description, and a page indicator (dots, current dot is a short blue pill). Bottom: primary "Next" button full width; the last card says "Get started". Show 3 cards side by side as frames.
PART 2 — Coach marks on the real home screen: the screen is dimmed with a 60% navy #172033 overlay, one element is cut out with a rounded highlight ring (2px white + soft blue glow). Next to it a white tooltip card (radius 12px, 1px border) with a step counter "1 of 4", a bold one-line title, one sentence, and "Skip tour" (text) and "Next" (small primary) buttons. A small arrow points from the tooltip to the highlighted element. Show 2 frames: one highlighting a bottom navigation item, one highlighting a card in the page.
PART 3 — Finish: a small bottom sheet "You're all set" with a check icon tile, one sentence, "Start" primary button, and a link "Replay tutorial anytime from your account menu".
```

### I1. Gym owner tutorial
```
Same design system and tutorial pattern. Gym owner tutorial.
Welcome carousel (4 cards):
1. "Run your gym in one place" — See clients, trainers, bookings and billing for Iron House.
2. "Build your team" — Invite managers and trainers by email from Team.
3. "Match clients with trainers" — Approve join requests and choose each client's trainer.
4. "Stay on top of the day" — Bookings, conflicts and requests show up under Needs attention.
Coach marks on the owner Dashboard (bottom bar: Dashboard, Schedule, Clients, Training, More):
1. Highlight the "Needs attention" card — "Start here each day: bookings to answer, clashes and requests."
2. Highlight the Clients tab — "Invite clients and choose their trainer."
3. Highlight the More tab — "Team, Billing and Settings live here."
4. Highlight the avatar in the app bar — "Switch workspaces, see invitations or open your own training."
```

### I2. Gym manager tutorial
```
Same design system and tutorial pattern. Gym manager tutorial (same as owner but without billing).
Welcome carousel (3 cards):
1. "Help run Iron House" — You can manage clients, trainers and the schedule.
2. "Answer bookings fast" — Accept, decline or move sessions from Schedule.
3. "See how clients progress" — Training records and client progression for the whole gym.
Coach marks on the Dashboard: Needs attention card, Schedule tab, Clients tab, More tab ("Team and Settings").
```

### I3. Gym trainer tutorial
```
Same design system and tutorial pattern. Trainer at a gym tutorial (bottom bar: Dashboard, Schedule, Clients, Training, Settings).
Welcome carousel (4 cards):
1. "Your clients, your sessions" — Everything you need to coach at Iron House.
2. "Set your hours" — Add working hours and days off so clients can book you.
3. "Record training set by set" — Log exercises, reps and weight after each session.
4. "Track progress" — Measurements, goals and photos for each client.
Coach marks on the trainer Dashboard:
1. Highlight the client code card — "Share this code so clients can request you."
2. Highlight the "My availability" button on Schedule — "Clients only see times inside your hours."
3. Highlight the Training tab — "Record what your clients did after each session."
4. Highlight a client row on Clients — "Tap a client to see their progress."
```

### I4. Independent personal trainer tutorial
```
Same design system and tutorial pattern. Independent personal trainer tutorial (bottom bar: Dashboard, Schedule, Clients, Training, More).
Welcome carousel (4 cards):
1. "Your coaching business" — Clients, bookings, training and progress in one app.
2. "Bring your clients" — Invite them by email or share your client code.
3. "Let clients book you" — Set your hours and session lengths; you approve each booking.
4. "Your plan" — Start a free trial; clients never pay for FitCoach.
Coach marks on the Dashboard: client code card, Schedule tab ("Answer booking requests here"), Training tab, More tab ("Billing and Settings").
```

### I5. Client tutorial
```
Same design system and tutorial pattern. Client tutorial (bottom bar: Home, Workouts, AI Coach, Progress, More).
Welcome carousel (4 cards):
1. "A plan made for you" — Fill in your profile and your AI coach builds your training plan.
2. "Log every workout" — Strength, cardio, flexibility and recovery in a few taps.
3. "Ask your coach" — Questions about training and recovery, answered from your own data.
4. "Train with a real trainer" — Connect with a trainer code, book sessions and track body progress.
Coach marks on Home:
1. Highlight "Your training plan" card — "Today's workout is here."
2. Highlight the AI Coach tab — "Chat with your coach anytime."
3. Highlight the Progress tab — "See your week, month and year."
4. Highlight the More tab — "Appointments, sessions, body & goals and your trainers."
```

### I6. Staff waiting for an invitation
```
Same design system and tutorial pattern. A single welcome card for someone who chose "I work at a gym" but has no invitation yet: illustration of an envelope, title "Waiting for your gym", text "Ask your gym owner or manager to invite the email you signed in with. It will appear on the next screen.", primary "OK".
```
