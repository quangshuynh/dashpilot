# Unsaved entries

A driver types an amount between orders, and the phone has other plans: the delivery app comes
forward, the screen locks, or iOS ends DashPilot while it is in the background. What was typed into
one of DashPilot's money forms and not yet saved is kept on the device, and the next time that form
opens it is offered back.

An unsaved entry is not a record. Nothing counts it, nothing exports it, and it becomes a record only
when the driver taps Save.

> Every amount and note in this documentation is synthetic.

## Which forms keep one

| Form | Opened from | What is kept |
| --- | --- | --- |
| Add Expense | Money and All Recorded Expenses | Amount, category, date and note |
| Edit Expense | An expense row | Amount, category, date and note |
| A shift's Add Earnings or Edit Earnings | A completed shift's details | The amount |
| A delivery's Add Earnings or Edit Earnings | A completed delivery in its shift's details | The amount |
| The delivery confirmation that offers back an expected amount | Marking a delivery delivered | The amount, kept as that delivery's entry |

There is one entry per form and record: one for a new expense, one for each expense being corrected,
one for each shift's earnings and one for each delivery's pay. The delivery confirmation and the
delivery's own earnings form share an entry, because both record the same amount.

Shorter forms (a tip, a delivery's expected pay, a vehicle, the gas price, a shift's times, a
shift's vehicle, a pickup place's new spelling) keep nothing after the app is closed, but the rules
in the next section protect them too.

## Closing a form that holds changes

- **A swipe down does not throw away what was typed.** While a form holds anything that differs
  from what it opened with, the sheet cannot be dismissed by dragging it. **Cancel** (or **Not Now**
  on the delivery confirmation) is still one tap and still discards. This applies to every form
  above and to the shorter ones.
- **Save writes once.** A second tap on Save while the sheet is closing does nothing, so a double
  tap records one expense, one tip or one vehicle, never two. A Save the app refuses, such as a
  negative amount, leaves the form open and able to save the corrected entry.
- **Returning to a form never resets it.** A form fills itself from the record once per
  presentation, so coming back from a picker or from the background leaves what the driver typed in
  place.

## What is kept, exactly

- **As typed.** The amount is kept as the characters in the field, so `18.40` comes back as
  `18.40`, not as a number that is formatted again.
- **Empty stays empty.** A field the driver cleared comes back empty. It never comes back as
  `$0.00`, because an amount of nothing and no amount are different facts.
- **The date it showed.** A new expense comes back with the date its form showed when it was
  typed, even if that was days ago. It is never moved to today, and it never moves into a
  different week or month because time has passed.
- **When it is kept.** On every change, and again as the app moves to the background, because iOS
  gives an app ended in the background no later moment to save in.

## When it is offered back

The form opens with what was typed already in its fields, and a notice above them:

```
Restored unsaved changes from 9:05 AM.
Discard Changes
```

The time is the last change; when that was not today, the day is named too. The notice is part of
the form rather than an alert, so the driver can simply finish the entry and save. **Discard
Changes** puts back what is saved for the record (or an empty form for a new expense) and forgets
the entry. Both are read by VoiceOver as separate elements, and the button keeps a full-width target
at least 44 points tall at every text size.

## When it is thrown away instead

An entry is offered back only while it still describes what the driver was looking at. It is
discarded, never applied, when:

- **It is older than seven days**, counted from its last change.
- **The record changed since it was typed.** Each entry remembers the record's saved values when
  typing began. If those are no longer the record's values (the expense was corrected on another
  visit, or the shift's earnings were recorded another way), the entry was typed against something
  that is gone. Removing a delivery's expected amount does not count, because the entry is for what
  it paid.
- **The record no longer exists.** Deleting an expense forgets the correction typed against it, and
  deleting a shift forgets the entries for its earnings and for each of its deliveries.
- **The driver finished with the form**: Save, Cancel, Not Now or Discard Changes.
- **It is damaged**, which costs that one entry and nothing else.

Every launch also sweeps out entries that could no longer be offered back, so nothing stale waits
on the device for a form that may never be opened again.

The delivery confirmation is not raised again by a relaunch. An amount edited in it and not
recorded is offered back when that delivery's earnings are next opened from its completed shift.

## An unsaved entry is not a record

Money, Home, History, Insights, period summaries, JSON and CSV exports, the Live Activity, Siri and
Shortcuts, and every other figure read only the records the driver saved. A shift with no recorded
earnings still has none while an entry holds an amount for it, and its coverage still says so.
`EditorDraftTests` loads the same period and builds the same export with and without entries present,
and requires the results to be identical.

## Where entries are kept

- In the app's own preferences (`UserDefaults`), under one key, on this device only. They are not
  synced and are never exported.
- **They are included in the device's backups** (iCloud or a computer), like the rest of the app's
  data, and they are removed with the app.
- There is no setting that deletes all of DashPilot's data; deleting the app removes the entries
  with everything else.
- Logs record that an entry was discarded and why (for example, that it expired or that its record
  changed), and how many a launch swept. They never record an amount, a note, a date or which
  record an entry belonged to.

UI tests and other debug launches over a throwaway store keep their entries in a separate
preferences suite, emptied at launch, so a test never sees or overwrites a driver's own entries.
The `-dashpilot-keep-test-drafts` launch argument keeps that suite across one relaunch, which is how
the expense journey proves an entry survives the app being terminated.

## What has been checked, and where

On the iOS Simulator:

- `testExpensesAreRecordedRefusedCorrectedAndSummarised` types an amount into Add Expense, checks a
  swipe down does not dismiss the form, terminates the app, relaunches it, and checks the notice
  and the amount `18.40` are offered back, then discards them and checks the form is empty.
- `EditorDraftTests` covers keeping and restoring, expiry at seven days, a changed or deleted
  record, an empty amount, the date being kept, discarding on Save, Cancel and Discard Changes, the
  launch sweep, the separate test suite, and that no Money figure or export reads an entry.
- `ShiftLifecycleReliabilityTests` covers returning to the app: a second start, a reload of the store
  or a relaunch never makes a second running shift, an ended shift is not brought back, a Save
  tapped twice writes one record, and a shift's entry is offered only to that shift.

Not yet checked on a real device:

- iOS ending the app for memory while it is in the background, rather than a test terminating it.
- Locking the device with a form open and the keyboard up, then unlocking it.
- Restoring a device backup that carries entries, and what the launch sweep does with them.
