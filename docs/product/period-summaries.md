# Period summaries

## Home's weekly overview

![Home's completed-week overview with earnings coverage](../images/screenshots/home-workspace.png){ width="260" }

Home opens with the next work action and a **This Week** overview of completed shifts. The week
uses Monday-to-Sunday boundaries in the device calendar and timezone and assigns each completed shift by its start, including an
overnight shift in full. Running shifts never contribute, even if they already have earnings.
Home, Work History, Older Weeks, Money, and weekly reports share this convention, including
previous-period comparisons. Headings show Monday through Sunday inclusively.

The headline is recorded **shift gross earnings**, independent of delivery amounts. Working time
excludes pauses. Gross per working hour uses the sum of recorded shift earnings divided by the sum
of positive working hours from the same contributing shifts. Each metric states its coverage.
Missing earnings say **Earnings not recorded**; explicit zero is a recorded amount. Without a valid
positive denominator the hourly rate is unavailable. Home does not infer expenses or show profit.

If completed shifts have hourly-target snapshots, Home uses the existing count against each shift's
own starting target, including its unavailable-rate explanation. It introduces no weekly dollar goal.
Three recent completed shifts reuse the existing detail and correction paths, across all weeks.
Home omits mileage from these rows so opening the dashboard requires no route read. **View History**
opens Work's existing History, and **Open Money** reaches recorded expenses and deeper summaries.
Expenses recorded without completed work still receive that Money entry point. No expenses recorded
means no records, not no actual costs.

**Money's reporting period.** A native **Period** menu offers **This Week**, **Last Week**,
**This Month** and **Custom Range**. Under the menu, a heading names the exact bounds every figure
describes, such as `Last Week` over `Oct 26 - Nov 1, 2026`. This Week and This Month follow the
calendar: they are the week or month containing today, bounded by Monday and the following Monday,
or by the first day of this month and of the next. Last Week opens the week before the current one.
While a week is selected, Previous and Next arrows browse one Monday-to-Sunday week at a time, with
or without records, and Next stops at the current week. A month or a chosen range shows no arrows,
because neither has an unambiguous step. Custom Range asks for two inclusive dates through the same
date sheet as Period Summaries, refuses an end before the start or after today, and keeps the
chosen dates when another preset is shown, so choosing Custom Range again returns to them;
**Change Dates** edits them. The selection is calendar state only: loading, saves, edits, tab changes
and returning to the foreground never move it, and a result loaded for any other period is never
shown for it. A browsed week and a custom range are kept as calendar dates, so after the device
changes time zone they still show the dates the driver chose; This Week and This Month move to the
new zone's today. Money, Home, Insights, Period Summaries and Work Patterns re-read the clock at
midnight, on a time zone change and on returning to the foreground. Last Week chosen on a Sunday is
shown as an earlier week once Monday arrives, with the same dates, rather than silently becoming
the new last week. VoiceOver reads the menu as `Reporting period` with the selection as its value
(`This Week`, `Last Week`, `This Month`, `Custom Range` or `Earlier Week`), the arrows as
`Previous week` and `Next week`, and Change Dates as `Change custom date range`; Voice Control also
accepts the visible names. Every
preset uses the same loader and calculator, so gross, expenses, net, category filters and the fuel
estimate keep their meanings. Insights opens on the selected week, or on the latest week of a month
or range so far, and Period Summaries opens on the selected period, including a custom range's dates.

A driver who has not completed a shift yet sees `No completed shifts yet` with what will appear once
one is ended, on Home, Money, Insights and Period Summaries, instead of a grid of unavailable figures.
Nothing is predicted and no sample record is shown. A returning driver whose period is empty sees
that period's own empty state. With active work,
Home names running, parked or paused status and offers **Continue Shift**. Parked time remains working
time; paused time does not. Start and Continue use the shell's existing actions. Loading has its own
progress label; a failed read has a retry action and cannot be mistaken for an empty week. Saved
corrections and completed shifts invalidate visible data without requiring a tab switch or relaunch.

DashPilot summarises completed shifts over one **day**, one **week**, one
calendar **month**, or a **custom** range of dates the driver chooses. The
summary answers one question:

> What do the records DashPilot actually has say about this period?

It never answers *"what happened during this period"*. The app sees only what the
driver recorded, and an aggregate is where that gap is easiest to forget: four
shifts with three amounts between them still produce a total, and the total looks
like a week's earnings unless the screen refuses to let it. Every figure is
therefore shown with the count of shifts it came from.

## Which shifts are counted

**Only completed shifts.** A running shift is excluded from every figure. Its
working time is still growing and its amount is not final, so including it would
make a historical total change every second the driver worked.

**A shift belongs to the period containing its `startedAt`.** That is the whole
membership rule, and it is the same rule at every period length.

A shift that begins at 22:00 and ends at 02:00 belongs entirely to the day it
began on. Its money, its mileage and its deliveries are counted there, whole, and
nothing is counted again in the day it ended. Nothing is split at midnight:
those figures describe one working session, and cutting them at a boundary would
invent a division the records do not contain.

The same holds at a month or a range boundary. A shift starting at 23:00 on
30 September and ending at 02:00 on 1 October is **September's, entirely**. It
does not appear in October at all, and no part of its earnings, mileage, working
time or delivery count is moved across.

## Calendar semantics

Periods are built by `Calendar`, never by arithmetic on a fixed number of
seconds.

- **A day is not always 24 hours.** It is 23 on the day the clocks go forward and
  25 on the day they go back, and the summary's day boundaries follow that.
- **Every week starts on Monday and ends on Sunday**, regardless of the device's preferred
  first weekday. Internally it runs from Monday 00:00 up to, but excluding, the following Monday.
- **Time zone matters, and comes from the same calendar.** Which day a shift
  belongs to is decided in the driver's own zone.
- **A month is 28, 29, 30 or 31 days**, taken from `Calendar`. Nothing assumes a
  length, and stepping between months is calendar arithmetic — one step back
  from March lands on the whole of February, whichever February it is.
- **A week spanning a month or year boundary is one week**, and a month spanning
  a DST transition is still that month.

Period spans are half-open: `[start, end)`. A shift starting at exactly midnight
belongs to the day that is beginning, and to that day only.

## The four period lengths

| Period | How it is chosen | What decides its bounds |
| --- | --- | --- |
| Day | `‹ Today ›` | The driver's calendar |
| Week | `‹ This Week ›` | Monday through Sunday in the driver's calendar and timezone |
| Month | `‹ This Month ›` | The driver's calendar |
| Custom | A date-range sheet | Two inclusive dates the driver picked |

A period type is **a selection boundary and nothing else.** It changes which
shifts are counted, and nothing about what any figure means, which shifts
contribute to one, or how a rate is worked out. Everything below this line
applies identically to all four.

### Month and custom ranges are worked out from shifts, not from smaller periods

A month's per-hour rate is **its own amounts over its own hours**. It is never an
average of its weeks' rates, and a range's median pickup wait is never a median of
its days' medians.

!!! warning "The wrong answer, written down"

    A month holds two shifts, each paying `$100`: one over 1 hour, one over 9.
    The weeks they fall in report `$100.00/hr` and `$11.11/hr`, whose mean is
    `$55.56`. The month earned `$200` over 10 hours, so it is **`$20.00/hr`**.

    Both figures are computed by tests. Only one of them describes the month.

## Custom ranges

The driver picks a **start date** and an **end date** in a sheet, and both are
**included**. Choosing *1 September* and *7 September* selects seven days — which
is what a date range means everywhere else on a phone.

Internally that becomes the same half-open span every other period is:

```
1 Sep 00:00  ..<  8 Sep 00:00
```

The conversion happens in one place, so the interface's inclusive end and the
domain's exclusive one can never drift apart. A shift starting at exactly midnight
on the 8th is **outside** the range.

- **A reversed range is refused, not swapped.** An end date before the start date
  produces no period; the sheet says so and will not apply it. Quietly turning the
  dates round would answer a question the driver did not ask and hide the fact
  that they typed one wrong.
- **A one-day range is valid**, and covers exactly that day.
- **Neither date may be in the future.** Today is selectable; tomorrow is not.
  DashPilot summarises records it already holds and forecasts nothing, so a range
  reaching past today could only ever be empty by definition.
- **The time of day is ignored.** Both bounds are reduced to the start of their
  day in the driver's calendar.
- **Choosing is a draft.** Nothing recomputes while a picker is moving, and
  **Cancel leaves the previous selection exactly as it was**.
- **A chosen range opens on this week so far** — the first day of the current week
  through today. It is described as selected dates and never as "a week": once
  either end moves it is neither a week nor a rolling seven days.
- **The range is remembered while the screen is open**, so switching to Month and
  back returns to it. It is **not** persisted across launches: there are no saved
  reports and no named ranges.
- **A chosen range has no previous or next.** The range "after" *1–7 September* is
  not something the driver asked for, so there are no stepping controls — only the
  way back to the picker.

## Nothing is stored

Every figure is derived from the period's shifts each time it is asked for, like
recorded mileage, delivery active time and the per-shift rates. No weekly total,
count, rate or median is persisted. The schema is untouched by this feature, and
improving a calculation improves every past period at once.

## Coverage: the rule the whole screen exists for

**A missing input is never a zero.**

If four completed shifts exist and three have amounts recorded, the total of
those three is a real subtotal — and it is shown as one:

```
$284.50 recorded
3 of 4 shifts
```

The fourth shift is **not** counted as `$0.00`. A shift with no amount recorded
is a shift the driver has not told the app about, which is a different fact from
a shift that paid nothing.

An explicit `$0.00` **does** count as recorded coverage. A shift really can pay
nothing, and recording that is an answer.

The same rule runs through every figure:

| Figure | What is excluded | What is counted |
| --- | --- | --- |
| Gross earnings | Shifts with no amount recorded | Shifts with an amount, `$0.00` included |
| Working time | Shifts with no usable duration | Completed shifts with one |
| Delivery active time | Shifts whose deliveries describe no usable interval | Shifts with a measurable union |
| Non-delivery time | Shifts missing either half of the subtraction | Shifts with both |
| Recorded mileage | Shifts whose route measured nothing | Shifts whose route measured a distance, partial ones included |

## Gross earnings are the period's earnings source

The headline total is the sum of the amounts recorded **on shifts**.

Amounts recorded against individual deliveries are never added into it. They are
optional and routinely absent, a stacked pair may be paid as one, and bonuses and
adjustments post at shift level — so summing them would silently read every
unrecorded delivery as one that paid nothing.

There is also **no fallback**. A period whose shifts carry no amount shows no
total, even if its deliveries carry amounts.

### The delivery subtotal is reported separately

What the period's deliveries actually paid appears as its own labelled fact:

```
Recorded on deliveries
$24.25 recorded across 2 of 4 deliveries
```

Each delivery contributes its **effective earnings**: the platform-recorded amount plus every
[additional tip](earnings-and-metrics.md#additional-tips-are-separate-recorded-facts) recorded
against it. A delivery whose platform amount was never recorded contributes nothing, tips or no
tips, and counts against the coverage above: it paid the tips plus an amount nobody wrote down, so
there is no total of it to add. That is the same rule a delivery with no amount at all has always
been under.

It is never called the period's earnings, and **nothing derives a shortfall**.
`shift total − delivery subtotal` is not computed and not shown: the difference
between the two is ordinary rather than an error, and presenting it as a gap
would call an ordinary difference a discrepancy.

## Rates

A period rate divides a **sum of numerators** by a **sum of denominators**.

!!! warning "Never an average of the shifts' own rates"

    Two shifts each paying `$100`, one over an hour and one over nine hours, are
    `$100.00/hr` and `$11.11/hr`. Their mean is `$55.56`. The period earned `$200`
    over 10 hours, so the rate is **`$20.00/hr`**.

    Averaging shift rates would weight a 30-minute shift the same as an
    eight-hour one and would answer a question nobody asked.

### Each rate uses one paired subset

A rate's numerator and denominator always come from the **same** shifts: the ones
carrying both halves of it.

| Rate | Uses shifts with |
| --- | --- |
| Gross per working hour | An amount **and** a positive working duration |
| Gross per delivery active hour | An amount **and** a positive measurable delivery active time |
| Gross per recorded mile | An amount **and** a positive measurable recorded route |

A shift missing either half contributes **neither**. An amount from a shift with
no measurable route never lands on another shift's mileage denominator, because
that would produce a figure describing no period at all.

Each rate carries the count it was worked out from:

```
$2.18 / recorded mi
Based on 4 of 6 shifts with both earnings and a measurable route
```

A recorded `$0.00` is a valid numerator over a real denominator. A denominator of
zero is not a denominator: that shift leaves the rate entirely, taking its amount
with it. No rate is ever fabricated as zero or infinity.

The numerator is always the **shift** amount, for all three rates. Per-delivery
amounts never enter one.

### Against your target

When any shift in the period recorded a [target hourly earnings](earnings-and-metrics.md#a-personal-target),
a line under the per-working-hour rate counts how those shifts stood against **their own** targets:
`At or near target on 8 of 12 shifts`, with `· 2 without a rate` when some had a target and no
earnings. It is a count of shifts, never the period's rate against a target, because shifts can carry
different targets and a period rate is not any shift's. A period in which no shift had a target says
nothing about targets. History's weekly summaries carry the same line.

## Recorded expenses, and the net after them

A period also reports the operating costs the driver recorded in it, selected by
the **expenses' own dates** rather than through any shift, and what the recorded
gross earnings come to after them:

```
$48.60 recorded
Across 2 recorded expenses

Fuel                                            $42.10
Parking and tolls                                $6.50

Net after recorded expenses                     $37.65
Recorded gross earnings across 1 of 2 shifts, less 2 recorded expenses.
```

Three rules carry over from everything above, and one is new:

- **A recorded total is not the period's costs.** Anything the driver did not
  enter is missing rather than zero, and the app observes no purchase of its own.
- **An expense has no coverage pair**, because it has no denominator: nothing
  knows how many costs went unrecorded. The count of records is what is shown.
- **The net is never called profit**, is written in full every time, and is
  absent unless both halves were recorded.
- **The gross figures do not move.** Nothing is subtracted from the period's
  earnings, from any of the three rates, or from anything else on the screen.

A period holding expenses but **no completed shift** still shows them, under the
sentence saying no shift was recorded: a day off with a tank of fuel on it is not
an empty day.

See [Recorded expenses](expenses.md) for the model, the categories and the
reasons an expense is dated rather than attached to work.

## Recorded mileage

The period's mileage is the sum of the distances its shifts' routes measured.

**It is recorded mileage, not miles driven.** The distance across a gap is left
out rather than guessed at, so the total is a floor in exactly the way a single
shift's is — see
[Recorded mileage](recorded-mileage.md).

A shift whose route measured nothing contributes **no distance at all**. It is
never counted as zero miles.

A **partial** route does contribute, because its distance is factual. What it may
not do is disappear, so the count of partial routes is shown beside the total:

```
42.6 mi recorded
5 of 6 shifts measured · 3 partial
```

Those are three different statements — 5 shifts measured something, 1 measured
nothing, and 3 of the 5 are known to be missing part of their shift — and the
screen keeps them apart.

## Delivery active time

Each shift's delivery active time is already the **union** of that shift's own
delivery intervals, so deliveries worked at the same time are counted once. The
period adds those per-shift answers together.

**Nothing is unioned across shifts.** Two shifts are two recorded work sessions;
merging their clock times would silently repair a store holding overlapping
shifts instead of leaving the anomaly visible.

### Non-delivery time

Non-delivery time is derived **per shift** (`working − delivery active`, clamped
at zero) and then summed.

It is deliberately not `period working − period active`. Those two sums can come
from different sets of shifts: a shift can contribute working time while having
no measurable active time — and subtracting one from the other would produce a
duration belonging to neither.

It is still not idle time. See
[Earnings and metrics](earnings-and-metrics.md#non-delivery-time).

## Deliveries and pickup waits

Delivered and cancelled deliveries are counted **apart** and never added into a
single "completed" figure.

The period's pickup wait is the **median of the individual recorded waits** in
it:

```
Median recorded pickup wait
9 min
Based on 12 recorded pickups
```

It is not an average of each place's median: that would weight a place visited
once the same as one visited twenty times, and would be the middle of nothing the
driver experienced. Waits whose pickup was recorded automatically are
[left out, and said beside the figure](pickup-wait.md#pickups-recorded-automatically), by the same rule a
place's history uses. Which place a wait happened at stops mattering once the
sample qualifies.

Nothing is trimmed, and nothing is predicted. The word *typical* is deliberately
not used at period level, and no figure describes the next pickup.

A period may also state how many distinct pickup places its deliveries named.
That is a count and nothing else — **no ranking, no scoring, no earnings per
place**.

## Estimated fuel, and the estimated net after it

Under every recorded figure, a period states what its shifts are estimated to have spent on fuel and
what they are estimated to have been left with after it. Both come from the per-shift arithmetic in
[Estimated fuel and net](estimated-fuel.md), added up rather than worked out again.

Two things about this section are the point rather than details:

- **Coverage is stated in two units.** `4 of 6 shifts · 142.3 of 188.9 recorded miles` says how much
  of the work and how much of the driving is behind the figure. The covered subset is never presented
  as the period, and a period where nothing is covered says so rather than showing `$0.00`.
- **The estimated net is worked out over the shifts that record both halves**, an amount and an
  estimate, which is the paired-subset rule every rate here already follows. When that subset is not
  the whole period the screen says so in as many words.

**Estimated fuel is never combined with recorded expenses.** They are two sections, and no figure on
the screen subtracts both: a recorded `fuel` purchase and this estimate may describe the same fuel,
and DashPilot does not know which shifts a tank was burned on. Net after recorded expenses and
estimated net after fuel are two honest figures rather than one invented one.

## Comparing a period with the one before it

A period can be read beside the **equivalent period immediately before it**: today beside yesterday,
this week beside last week, March beside February, a chosen seven-day range beside the seven days
before it.

It is two sets of records and the differences between them. It is not a judgement, a score, a rank,
a streak, a goal, a trend or a forecast, and there is no third period anywhere in it.

### Which period is compared

| Selection | Compared with |
| --- | --- |
| Day | The calendar day before it |
| Week | The calendar week before it |
| Month | The whole calendar month before it, whatever its length |
| Custom range | The same number of calendar days, immediately before it |

A month keeps its own length. February is not stretched to 31 days and March is not trimmed to 28:
those are the months the driver's calendar has, and the comparison **states the difference in length
rather than correcting it**.

A chosen range is compared with an equal-length range and still has **no previous or next to step
to**. Naming the days a second figure came from invents no selection; moving the screen to a range
the driver did not choose would.

### Both figures are shown

```
Recorded gross earnings
$100.00 compared with $80.00
$20.00 more recorded
1 of 2 shifts, compared with 1 of 1 shift
```

The difference alone would be uncheckable. Both figures are printed, and the records behind **both**
sides are printed under them whether or not they agree — a figure can move entirely because one of
the two periods is more completely filled in than the other, and that line is where a driver sees it.

### More recorded is not better

A total moves by **more recorded** or **less recorded**. A rate moves by **higher** or **lower**.
Nothing in this feature says better, worse, improved, up, down, on track or behind.

The reason is the whole premise of the app: DashPilot holds the records the driver entered about work
it did not observe. A week with fewer recorded miles may be a quieter week, a week spent on another
app, or a week the phone stayed locked — and the app cannot tell those apart.

### When a percentage is shown

A percentage change is shown only when **all** of these hold:

- both periods have the figure,
- the previous figure is not zero,
- the selected period has **finished** — a part of a period against the whole of one is a ratio of
  two different amounts of time,
- **both** sides cover all of their records, and
- the change does not round to nothing.

Otherwise the difference is still shown and the percentage is not, with the reason beside it. Some
consequences of those rules are permanent:

- **Recorded expenses never carry a percentage.** They have no denominator at all: nothing knows how
  many costs went unrecorded, so no expense figure can ever be known to be complete.
- **A period holding a partial route carries no mileage percentage.** Partial capture is the
  ordinary case, and a partial route contributes real distance that is known to be short.
- **The period the driver is living in carries no percentage at all**, on any figure.

A figure whose previous side is **missing** has no difference either. Nothing is subtracted from an
absence: a week whose shifts carry no amount has not earned nothing, and reading it as `$0.00` would
manufacture a fall.

### What is compared

Completed shifts, working time, delivery active time, recorded gross earnings, the three rates,
recorded expenses, recorded mileage and deliveries delivered.

Two figures are deliberately left out:

- **Net after recorded expenses.** Each side is already the difference between two floors — earnings
  over the shifts that carry an amount, costs over the records that exist — so the difference between
  two of them moves with the driver's bookkeeping in a direction nothing can state.
- **The median recorded pickup wait.** Two medians taken over different pickups are two order
  statistics; subtracting one from the other describes no wait anybody experienced.

### One calculation, not two

Both sides are produced by the **same** calculator as the summary above them, from the same records,
over the same paired subsets, carrying the same coverage. A compared figure *is* the figure on the
screen above it. Nothing here averages a period's smaller periods, and no aggregate is stored.

## Empty and partial periods

A period with no completed shift shows a sentence:

```
No completed shifts recorded this week.
No completed shifts recorded this month.
No completed shifts recorded in this range.
```

Not a grid of zeroes. A week nobody drove is a week with no records, not a week
of no earnings and no miles.

A period still in progress is simply named — `Today`, `This Week`, `This Month` —
and never described as complete, final or projected. There is **no forecasting** of any
kind: nothing extrapolates a partial week to its end, and no figure is a target
or a pace. Where the period before it is shown beside it, the comparison says that this one has not
finished and withholds every percentage while that is true.

Which period is the current one is read when the screen opens and again whenever the app
returns to the foreground, so a summary opened before midnight and returned to after one
does not go on calling yesterday `Today`, or refuse to step forward to the day that has
begun. The re-read moves the **naming** only: the period on screen stays the one the
driver stepped to, and its figures do not change underneath them.

## What is deliberately absent

- **No charts in a period report.** Figures are read as text. Money's separate
  [Insights](insights.md) screen provides weekly charts and accessible exact values.
- **No third period.** A period is compared with the one immediately before it and
  with nothing else: no series, no trend line, no best or worst day and no streak.
- **No merchant ranking or profitability by place.** The pickup-place count is a
  count.
- **No comparison between period *types*.** A month is not shown beside its weeks,
  and nothing states how a range compares with the month it sits in.
- **No tax summaries.** Recorded costs and separately labelled fuel estimates are not
  deduction figures or claims of tax accuracy.
- **No cost per hour, per mile or per delivery**, and no shift-level net figure.
  See [Recorded expenses](expenses.md).
- **No projection or cumulative earnings goal.** Optional hourly-target snapshots remain contextual.
- **No quarters, years or all-time totals**, and no recurring or saved report.

## Accessibility

Every aggregate is spoken with the denominator that qualifies it, rather than
leaving VoiceOver to infer it from a caption nearby:

- *"Recorded gross earnings, 284 dollars and 50 cents, across 3 of 4 completed
  shifts."*
- *"Recorded mileage, 42.6 miles, measured across 5 of 6 completed shifts, 3 with
  partial route capture."*
- *"2 dollars and 18 cents gross earnings per recorded mile, based on 4 of 6
  shifts with both earnings and a measurable route."*
- *"Recorded expenses, 48 dollars and 60 cents, across 2 recorded expenses."*
- *"Recorded gross earnings, 100 dollars, compared with 80 dollars, 20 dollars more recorded, based
  on 1 of 2 shifts, compared with 1 of 1 shift. This day is still in progress, so a percentage
  against a complete day would compare different amounts of time."*
- *"37 dollars and 65 cents net after recorded expenses. Recorded gross earnings
  across 1 of 2 shifts, less 2 recorded expenses. Shifts with no amount are not
  counted … This is not profit, and not a tax figure."*

The period controls name what they do rather than leaving a chevron to be guessed
at — *"Previous month"*, *"Next month"*, *"Choose custom date range"* — and a
chosen range is spoken as what it is rather than as a bare pair of dates:

- *"Custom reporting range, Sep 1 – 7, 2026, 7 selected days."*

The screen leads with **Earnings**, then Time, Expenses, Driving, Deliveries, Estimated Fuel and the
comparison, and gathers the general explanation of each section in one **About These Figures**
section at the end. A qualification a figure would mislead without (partial coverage, a rate's paired
subset, a partial route, the net's caution, an estimate being an estimate, pickups left out) stays in
that figure's own row and spoken label, and Estimated Fuel keeps a one-line caution beside its
figures; what moved is only the general explanation, so at the largest text sizes no paragraph
stands between one figure and the next. The methodology is here. The period's name takes a row of its own above the two steps at those sizes,
so it never breaks inside a word.

Every figure keeps the coverage claim it had at a shorter period length. Reading a
month's earnings must not require inferring from elsewhere on the screen that the
statistic now covers thirty days.

## Privacy

Aggregation happens entirely on device, in memory, from data already stored.
Nothing is logged: no period total, no mileage, no rate, no median, no recorded
cost, no net figure, no difference between two periods, no selected month and neither end of a
chosen range. The selection is not persisted either. There is no networking and no analytics anywhere in the project.
