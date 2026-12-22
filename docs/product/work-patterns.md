# Work patterns

Money's **Time, distance and deliveries** section opens **Work Patterns** for the period Money has
selected: a week, a month or a custom range. It groups that period's completed shifts by the day of
the week and the part of the day each one started, and shows how long delivered deliveries took. It
reads exactly the records Money's own figures come from, so the two always agree.

![Work Patterns for a month: the highest recorded rate, a chart by weekday and one row per day](../images/screenshots/work-patterns.png){ width="260" }

## What is grouped

- **By day of week.** Monday through Sunday, in that order whatever the device's first weekday.
- **By start time.** Five parts of the day, named with their hours on each row:

| Part of the day | Shifts that started |
| --- | --- |
| Morning | 5:00 AM to 10:59 AM |
| Midday | 11:00 AM to 1:59 PM |
| Afternoon | 2:00 PM to 4:59 PM |
| Evening | 5:00 PM to 8:59 PM |
| Late night | 9:00 PM to 4:59 AM |

A shift counts once, on the day and in the part of the day it started, even when it ran past
midnight. Its gross is recorded once per shift, so it is never split across the hours the shift
covered. Hours follow the device's clock and time zone, including on the days clocks change.

## The figures

The **Compare** menu chooses what the chart and rows show for each group:

- **Gross per working hour.** Recorded gross divided by working time over the shifts that have
  both. It is a paired total, not an average of shift rates, so a long shift weighs more than a
  short one.
- **Recorded gross.** The sum of recorded amounts. A shift with no amount is missing, not zero.
- **Working time.** Shift time with pauses removed.
- **Completed shifts.** How many shifts started in the group.

Each row states its evidence, such as `2 of 3 shifts with both earnings and working time`. A group
with no completed shifts has no bar, and the days or parts of the day with none are named in one
line under the rows. A triangle on a bar marks a figure from only some of the group's shifts. Under
accessibility text sizes the chart is left out, because every row already says what it would show.

Expenses are not grouped: an expense has its own date and belongs to no shift.

## The highest recorded rate

Above each chart one sentence can name the group with the highest gross per working hour, for
example `Friday recorded the highest gross earnings per working hour: $29.08, based on 2 of 3 shifts
with both earnings and working time.` It appears only when:

- at least two groups each have **two or more** shifts with both an amount and working time, and
- one group's rate is strictly higher than every other's. A tie names nothing.

Otherwise the sentence explains why there is nothing to name. Under it, the screen says the figure
comes from records in this period and is not a prediction of what any day or time will pay. Work
Patterns never recommends when or where to work.

## Delivery durations

**Median delivery** is the middle duration of the period's delivered deliveries, from accepting a
delivery to marking it delivered, with the shortest and longest beside it and how many delivered
deliveries had a usable duration. A chart and rows count deliveries in five ranges: under 15
minutes, 15 to under 30, 30 to under 45, 45 to under 60, and 60 minutes or longer.

Each delivered delivery counts once. Stacked deliveries overlap, so their durations are never added
together. Cancelled deliveries and deliveries still in progress are not included.

## Limits

- Groups with few shifts say little. The evidence line on every row is there to read first.
- A shift's gross covers the whole shift, so an evening group's rate includes any part of that
  shift that ran past 9:00 PM.
- Durations are only as accurate as the moments each step was recorded.
- Nothing here is a forecast, a score or a ranking of the driver.
