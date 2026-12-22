# Recorded expenses

DashPilot records the operating costs a driver enters, so a period's gross
earnings can be read beside what the work cost. Every figure in this page is
built out of records the driver typed, and nothing else.

> Every amount and note in this documentation is synthetic.

## Money workspace

![Money's selected week, earnings coverage, recorded expenses and net](../images/screenshots/money-workspace.png){ width="260" }

Money opens on the current Monday-to-Sunday week. The Period menu, the exact date heading and the
week arrows come first; [Period summaries](period-summaries.md) describes the presets and browsing.
Insights and Add Expense sit in the navigation bar. The screen then reads from most to least
important:

1. **Summary.** Recorded shift gross with its completed-shift coverage, then four compact tiles:
   recorded expenses, net after recorded expenses, gross per working hour and working time. All
   five come from the first, financial read (shifts and expenses only), so they appear without
   waiting for routes. Net subtracts recorded costs only when both earnings and expenses have
   recorded values. It can be negative and is not profit or a tax figure. An expense-only period
   shows its costs without inventing zero earnings or a net.
2. **Time, distance and deliveries.** Total shift time (start to end, pauses included, with the
   paused time it holds, beside the summary's working time, which excludes pauses and is what every
   hourly rate divides by), delivery active time (overlapping deliveries counted once),
   non-delivery time, gross per active delivery hour, recorded mileage with partial-route coverage,
   gross per recorded mile, the amount recorded on deliveries and the additional tips inside it.
   These need deliveries and routes, so a second read fills them while the summary is already
   visible. Delivery amounts and tips are independent of shift gross and are never added to it.
   **Work Patterns** at the end of the section groups the same period's shifts by weekday and start
   time and shows delivery durations; see [Work patterns](work-patterns.md).
3. **By day.** A chart of recorded gross beside recorded expenses for each day so far, then every
   day that holds a completed shift or an expense, newest first. Expense-only days are listed.
   Ranges longer than 31 days are divided into Monday-Sunday weeks, and ranges longer than 186
   days into months, each clipped to the selected range. Weekly bars always run Monday to Sunday,
   whatever the device's first weekday, and the axis labels each slice once. Each row opens that
   day's (or week's) full report. The slices are built by the same calculator from the same records as the summary,
   so they always add back up to it.
4. **Expenses.** Recorded expenses by category, in category order with a proportional bar; tapping
   a category filters the list, and tapping it again shows every category; the breakdown stays in
   place while filtered. The list is newest first, with stable identity breaking equal-date
   ties. The labelled filtered subtotal changes with the list; the summary's expenses and net still
   include every category. No records anywhere, no records in the period, no matching category and
   failed loading have distinct states.
5. **Compared with the previous period.** Gross, working time, gross per working hour and recorded
   expenses beside the preceding equivalent period (the week, month or equal-length range before).
   No percentage is shown while the selected period is in progress.

Before any shift has been completed or any expense added, Money says that no completed shift exists
yet and what will appear here once one does, instead of a grid of unavailable figures. A period
with expenses but no completed shift says `No completed shifts in this week` (or month, or range)
under recorded gross rather than `0 of 0`. Saving a record or returning to the app refreshes the
figures in place: the ones on screen stay until the new ones arrive, so nothing flashes empty.

Missing amounts are never drawn as zero: a day with no recorded amount leaves a gap, a recorded
`$0.00` is marked with a dot and a day whose shifts only partly recorded earnings is marked with a
triangle. At accessibility text sizes the chart gives way to the list, which states every amount.

Money deliberately shows no net-after-recorded-expenses per hour and no platform breakdown. That
figure would divide costs dated to a period by hours recorded on shifts, the mixed-population rate
this project refuses (see [Money and metrics](../architecture/money-and-metrics.md)). The hourly and
per-mile figures Money does show for a net are **estimated net after fuel**, which belongs to the
same shifts as its denominator (below). DashPilot records no delivery platform, so there is nothing
honest to group by.

Tap an expense to use the existing editor. Editor deletion and swipe deletion each ask once before
removing the selected record. Cancel changes nothing. Failed changes are shown and remain unsaved.
Changing an expense's date or category refreshes the affected lists and summaries after a saved write.

**Fuel and estimated net** comes last. `Fuel purchases` is the period's recorded `Fuel` expenses,
from the financial read, shown even for an expense-only period. `Estimated fuel used` is worked out
from recorded miles and each shift's saved vehicle and gas price, with shift, mileage and
partial-route coverage and a line stating the assumptions (a range where shifts differ). The two are
never added together or netted against each other, and the estimate is never subtracted from net
after recorded expenses. `Estimated net after fuel` with its per-working-hour and per-recorded-mile
rates follows, each over its own paired subset of shifts. The estimates use the same delivery and
route read as the time and distance section. See [Estimated fuel and net](estimated-fuel.md#in-the-money-workspace).

![Fuel and estimated net: recorded fuel purchases kept apart from the partial-route fuel estimate and the estimated net after fuel](../images/screenshots/money-filter-fuel.png){ width="260" }

All Recorded Expenses opens the full ledger. Period Summaries starts on Money's selected week and
provides days, weeks, months, custom ranges, comparisons and explicit JSON/CSV export. No expense
ledger, storage shape or category is added for the workspace.

## What an expense is

Four facts, all entered by the driver:

| Fact | Required | Notes |
| --- | --- | --- |
| Amount | Yes | Decimal, never negative. A recorded `$0.00` is allowed and means the driver recorded that this cost nothing. |
| Date and time | Yes | When the cost was incurred, not when it was typed. |
| Category | Yes | One of five: fuel, parking and tolls, maintenance, supplies, other. |
| Note | No | A short reminder, up to 120 characters. |

## What DashPilot does not do

**It observes no purchase.** There is no card, bank, receipt, email or
delivery-platform connection anywhere in the app, and no network access at all.

**It estimates nothing, and nothing estimated becomes an expense.** A cost that
was not entered does not exist here. DashPilot can estimate a completed shift's
fuel from its recorded mileage and two figures the driver assumes, but that
estimate is a separate thing in a separate place: it creates no expense, changes
no expense, and is never added to or netted against any total on this page. See
[Estimated fuel and net](estimated-fuel.md), and the section below on the overlap
the app states rather than resolves. There is still no cost per mile, no vehicle
wear and no depreciation.

**There are no tax features.** No deduction, no mileage allowance, no
classification of a cost as claimable, and no figure in the app is a tax figure.
The categories are a driver's own labels and deliberately do not resemble a tax
form.

## An expense belongs to a date, not to a shift

This is the substantive decision behind the whole feature.

An expense carries the moment it happened and has **no relationship to a shift or
a delivery**. A period contains an expense if that moment falls inside the
period, by exactly the rule that puts a shift in a period.

The reasons are the facts of the work:

- A tank of fuel is burned across several shifts and several days.
- A set of tyres is spread over thousands of miles and hundreds of deliveries.
- A parking charge might belong to one delivery, but the driver did not say which
  one and the app cannot know.

Attaching a cost to whichever shift happened to be running when it was typed
would record an attribution the driver never made, and no later screen or export
could tell it apart from one they did. That is the same failure DashPilot refuses
when it declines to divide a shift's earnings among its deliveries.

Two consequences follow, and both are deliberate:

- **No recorded cost is attached to a shift or a delivery**, so no recorded net
  figure exists at shift level. Net after recorded expenses is a period figure
  and stays one.
- **There is no cost per hour, per mile or per delivery.** The numerator would
  come from records dated to a period and the denominator from work recorded on
  shifts, which is the numerator-from-one-population figure this project refuses
  to publish everywhere else.

A completed shift does show an **estimated** net after fuel, and that is not a
counter-example: its subtrahend is derived from that shift's own recorded mileage
and its own recorded assumptions, not from any expense the driver entered. See
[Estimated fuel and net](estimated-fuel.md).

## A recorded fuel cost and an estimated one can describe the same money

A driver who records the fill-up that paid for a shift's miles now has two
figures about overlapping money, in two places: this recorded expense, dated to a
day, and that shift's estimated fuel cost.

**DashPilot states the overlap rather than resolving it.** It does not know which
shifts a tank of fuel was burned on, so any automatic matching would be an
attribution the driver never made, which is the same refusal behind an expense
having no shift at all. The two are kept apart everywhere: neither is derived
from the other, nothing adds them together, and no figure in the app nets one
against the other. Reading both is reading two different things, and the screens
say which is which.

At **period** scope the two now appear on one screen, which is where a reader is
most likely to add them by accident. They are in two sections, each labelled for
what it is, and the period carries **two** net figures rather than one combined
one:

- **Net after recorded expenses** is recorded gross earnings less the costs
  entered here.
- **Estimated net after fuel** is recorded earnings less an estimate, over the
  shifts that record both halves.

Nothing subtracts both, because subtracting both under one label would count the
same fuel twice. The footer under the estimate says so. See
[Estimated fuel and net](estimated-fuel.md#estimated-fuel-and-recorded-expenses-are-never-combined).

## Categories

Five, and no more:

| Category | What it holds |
| --- | --- |
| Fuel | Fuel or charging. |
| Parking and tolls | The cost of getting the vehicle to and through the work. |
| Maintenance | Servicing, tyres, repairs, a wash. |
| Supplies | Bags, mounts, cables and the like. |
| Other | Everything else. Claims nothing about what the money was for. |

The set is closed on purpose. Custom categories would need naming,
normalisation, renaming and merging, the apparatus that pickup identity needs, and would turn a
four-tap record into a filing exercise.

A stored category a build cannot recognise reads as **other**. That is reachable
only by running an older build against a store a newer one wrote; the amount, the
date and the note are still the driver's records, and losing the row to an
unknown label would be the worse failure.

## Recorded expenses in a period summary

The period summary reports what was recorded and what it comes to, with the
number of records behind it:

```
$48.60 recorded
Across 2 recorded expenses

Fuel                 $42.10
Parking and tolls     $6.50
```

**A recorded total is not the period's costs.** DashPilot holds the rows the
driver typed and nothing else, so the total is a floor in exactly the way
recorded mileage is a floor on the miles driven.

There is **no coverage pair** on an expense total, and its absence is deliberate.
A coverage pair needs a denominator, the records that *could* have contributed, and expenses have
none: nothing on the device knows how many costs a driver
incurred and did not enter. Writing "3 of 3 expenses" would state a completeness
the app cannot observe. A count of what was entered is the whole of what can
honestly be said.

A category with nothing recorded in it is **left out**, never listed at `$0.00`.
A driver who has never entered a maintenance cost has not recorded that
maintenance was free.

## Net after recorded expenses

```
Net after recorded expenses                                  $37.65
Recorded gross earnings across 1 of 2 shifts, less 2 recorded expenses.
Shifts with no amount are not counted, and costs you did not enter are not
subtracted. This is not profit, and not a tax figure.
```

The figure is the difference between two subtotals of things the driver typed:

- gross earnings recorded on the period's completed shifts, over the shifts that
  carry an amount, and
- the expenses recorded in the period, over the records that exist.

It is called **net after recorded expenses**, in full, everywhere it appears. It
is never shortened to "net", and never called profit, take-home pay, earnings
after costs or a taxable amount. Both subtotals may be incomplete, so their difference is
not a bound on actual profit.

The figure may be **negative**. A period whose recorded costs exceed its recorded
earnings is a fact, not an error.

### When there is no net figure

The amount is absent unless **both** halves were recorded, and each refusal has a
reason:

| State | What is shown | Why |
| --- | --- | --- |
| No expense recorded | No figure, and a sentence saying nothing was recorded to subtract | The difference would equal the gross exactly, and showing that as a *net* would assert the period cost nothing |
| No shift amount recorded | No figure, and a sentence saying there are no recorded earnings | A "net" of nothing minus recorded costs is a negative number, which beside a period's work reads as a loss the records do not establish |

A driver who genuinely spent nothing can record `$0.00`, which is a recorded
expense and does produce a net.

### The gross figures do not move

Recording an expense changes **nothing** about gross earnings, the three gross
rates, recorded mileage or any other existing figure. The net is a new figure
beside them, never a redefinition of one, and the word *gross* stays on every
figure that is gross.

## A day with costs and no work

A driver can buy fuel on a day they did not drive. Such a day still shows

```
No completed shifts recorded on this day.
```

and, below it, the expenses recorded on it. The record is not hidden behind a
sentence about shifts, and the day can be exported.

## Recording and correcting

Expenses appear in the selected Money week; **Money > All Recorded Expenses** opens the full ledger. Money also opens
**Period Summaries**, including existing period comparisons and export. An expense belongs to a
date, not a shift or delivery; there is still one ledger and one editor. Settings is available from
the toolbar on each workspace root.

- **Nothing is written until Save.** Cancel writes nothing, and Save writes once: a second tap
  while the sheet closes adds no second expense.
- **What was typed is not lost.** A form holding changes cannot be swiped away, only cancelled, and
  if the app is closed before Save, the entry is kept on the device and offered back the next time
  that form opens, with the date it showed. It is not an expense until it is saved, and nothing
  counts or exports it. See [Unsaved entries](unsaved-entries.md) for when it is discarded
  instead.
- **Editing replaces every fact at once**, so a refused edit leaves the record
  exactly as it was.
- **Deleting asks once for confirmation and removes only that record.** Nothing else in the app changes, and
  deleting a *shift* never deletes an expense: the two are unrelated rows.
- **A date cannot be in the future.** An expense is something that already
  happened, and a mistyped year would silently drop the record out of every
  period the driver looks at. The bound is re-read when the app returns to the
  foreground, so an editor left open across a midnight does not refuse the day
  that has begun; the date already chosen is never rewritten.
- **A negative amount is refused** by the model, not only by the screen.

Typing an amount and a note is a stopped-vehicle task. Nothing in the expense
flow is presented during a shift's driving controls or during a delivery.

## Export

**JSON carries expenses.** A day, week, month, range or all-history export
includes every expense dated inside it, with its note, plus the period's recorded
expense total by category and the net after it.

**A single shift's export carries none**, because no expense belongs to a shift.
Export a period to see costs alongside work.

**CSV carries none either.** Its rows are deliveries, and an expense belongs to a
date rather than to a delivery, so it has no row in that table, and DashPilot
will not invent one. The format picker says so before the file is written.

The export **format version did not change**: the additions are new keys beside
the existing ones, no field was removed, renamed or redefined, and a reader that
ignores unknown keys is unaffected. See
[History export](history-export.md#version-history).

## Privacy

An expense is as sensitive as the rest of a driver's history, and a note is free
text they typed.

- Nothing is logged but the **category** of a change and whether a note exists. Never the amount,
  never the date money was spent, and never a word of a note.
- Expenses stay on the device. They leave only through an export the driver
  started and shared.
- Nothing is uploaded, and there is no network access anywhere in DashPilot.

## Limitations

- **No recurring expenses**, no templates and no reminders.
- **No receipts, photographs or attachments.**
- **No merchant, payment method or vehicle** on a record.
- **No cost per mile, per hour or per delivery**, by decision rather than by
  omission.
- **No shift-level or delivery-level net figure built from recorded costs.** A
  shift's estimated net after fuel is derived from that shift's own mileage and
  assumptions and subtracts no expense: see
  [Estimated fuel and net](estimated-fuel.md).
- **No reconciliation between a recorded fuel expense and an estimated fuel
  cost**, deliberately.
- **No expenses in the CSV export**, and no separate expense export.
- **No import**, so an expense recorded elsewhere cannot be brought in.
- **No tax anything**, at all.
