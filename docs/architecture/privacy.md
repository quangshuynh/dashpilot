# Privacy and logging

DashPilot is local-first by construction, not by policy. There is no network code in the project, so
there is nothing to configure, disable or trust.

## What that means concretely

- All data stays on device. There are no accounts, no sync, no analytics, no telemetry and no ads.
- There is no third-party SDK of any kind, so nothing is collected on anyone else's behalf.
- Recorded route samples never leave the device.
- Precise coordinates, routes, earnings, recorded costs and the notes written on them, delivery
  history, pickup-place names and the waits recorded at them are treated as sensitive: they are not logged, and they are never committed to the
  repository. For a driver who
  works a small area, the places they pick up from are close to a description of where they are.
- Pickup places are typed by the driver. There is no geocoding, no place search and no directory
  lookup, so no name here was obtained from, or sent to, anywhere off the device.
- A route sample belongs to exactly one shift and is deleted with it, including when the driver
  deletes the shift themselves, so no coordinate is left behind belonging to a shift that no longer
  exists.
- Deletion is local and permanent. A deleted shift is removed from the device's store, and there is
  no copy anywhere else to remove it from.
- Location permission is requested at the When In Use scope only, and only when the driver taps.
- **The voice and Shortcuts actions carry no values and are not donated.** None of the nine intents
  takes a parameter, so nothing dictated is stored and no shortcut, suggestion or tile holds an
  amount, a place or a position. Of the eight the shift's Live Activity performs, only `Delivered N`
  takes one: the opaque identifier of the delivery the card named, so a stale card records nothing.
  It is never a name, an amount or a place. They are not discoverable: Siri and Shortcuts already offer those actions, and a second tile would
  be one more place for the vocabulary to drift. DashPilot does not donate performed intents to the system either:
  App Shortcuts are offered from installation, and a donation would additionally feed the system's
  prediction of what a driver does and when. See
  [Voice and system actions](../product/voice-actions.md).
- **The Lock Screen carries no money, no place and no position.** A Live Activity is readable by
  whoever is standing beside the phone without unlocking it, so the shift's card carries the working
  time, what the route has recorded, how the deliveries stand, how long each delivery in progress
  has been open, and the controls that apply, and
  nothing else: no amount, no rate, no total, no recommendation, no address, no pickup place and no
  coordinate. A delivery is named on the card by its position in the shift (`Delivery 2`), which is
  a local count and not a platform order number. The card is a picture of the store the app requested; there is no push token, no remote
  update and nothing that leaves the device. See
  [The shift on the Lock Screen](../product/live-activity.md).
- **Export is the one way data leaves, and it is a user action.** DashPilot writes a JSON or CSV file
  into a temporary directory on the device when the driver taps an export control, and hands it to
  the system share sheet. Nothing exports on a schedule, on shift end or at launch, and there is
  still no network code for anything to be uploaded through. Where the file goes next is whatever the
  driver picks in the share sheet — once it is in another app, a drive or a message, it is outside
  DashPilot. See [History export](../product/history-export.md).
- **A standard export contains no coordinates.** A shift's route appears in it as a measurement and a
  description of its coverage, never a latitude, a longitude, a timestamped position or a
  capture-session identifier. Exporting raw positions would be a separate, explicit feature with its
  own consent; there is a test asserting they are absent.
- **Expense notes are exported**, because they are the driver's own record and a file that dropped
  them would hand back less than they entered. They are free text and are treated exactly as a place
  name is: never logged, and out of the app only through an export the driver started.
- **Pickup place names are exported**, because they are part of the driver's own recorded history and
  the file would be much less useful without them. They can reveal where someone works. The
  normalised matching key is never exported.
- **Exports do not accumulate.** The temporary export directory is emptied before each new export and
  once at launch, so the app never holds a growing pile of copies of a driver's history.
- **A file name carries no content.** `DashPilot-Week-2026-08-31.csv` — a scope and a date, never a
  place, a merchant or an amount. A name shows up in share sheets, notifications and folder listings,
  often on someone else's screen.

## App-local preferences and privacy manifest

The welcome completion version is stored in `UserDefaults` under `onboarding.completedVersion`.
It describes this installation's introduction screens, is not exported, and does not change any work
record. `PrivacyInfo.xcprivacy` declares app-local preference access with reason `CA92.1`, no tracking
and no collected data types. The manifest does not change what the app records or sends.
See [release readiness](../development/release-readiness.md#privacy-as-a-submission-would-describe-it)
for the separate archive and submission checks.

[Unsaved entries](../product/unsaved-entries.md) are the other `UserDefaults` value, under
`editorDrafts.v1`: what a driver typed into a money form and did not save, kept so it can be offered
back after the app is closed. They hold amounts, dates and notes, so they are treated like the records
they would become:

- They are app-local, read and written only by the forms that kept them, and covered by the same
  `CA92.1` declaration.
- They are never exported, never shown outside their own form, and never read by any figure, summary,
  Live Activity or system action.
- Like the rest of the app's data, **they are included in device backups**, as `UserDefaults`
  always are, and they are removed with the app.
- An entry is discarded once it is saved, cancelled or discarded, once it is seven days old, once its
  record changes or is deleted, and at launch if it can no longer be offered back. Deleting a shift
  discards the entries for its earnings and for each of its deliveries, so nothing typed about a
  deleted shift stays behind.
- UI tests and other throwaway launches use a separate suite emptied at launch, so a test never reads
  a driver's entries and a driver never sees a test's.

## The logging rule

`AppLog` defines the OSLog subsystem and categories. Logs record lifecycle, state transitions,
counts and errors. Coordinates, addresses and earnings amounts are never logged.

| Category | Records | Never records |
| --- | --- | --- |
| `shift` | A shift started, ended or was deleted; a shift was paused or resumed; a shift was recorded as parked or as driving again; a transition refused; a failed store read or write | When a shift ran, when it was paused or parked, what it earned, how far it went |
| `delivery` | That a delivery started, advanced to a named state, or was refused by rule; how many deliveries an offer recorded and how many are now active on the shift; that a delivery moved between offers, that two offers were combined, that an offer was separated, and that an offer left holding nothing was removed; that a completed delivery's recorded times were corrected; a failed store read or write | Which delivery or which offers any of it was about, when any of it happened, where it happened, what it paid, which lifecycle stage a correction moved, what it moved to and how many stages moved, and how many deliveries a correction moved |
| `location` | Authorization transitions, Location Services availability, accuracy changes, unrecognised platform values | Any position, because this layer never reads one |
| `route-capture` | Capture started or stopped, why it could not start, how many samples were retained and persisted, and the *name* of the rule that rejected a candidate — including `routeSuspended`, for a fix that arrived while the vehicle was recorded as parked | Latitude, longitude, address or route geometry |
| `earnings` | That an amount was added, updated or removed, or that a save failed | The amount |
| `pickup-place` | That a place was assigned, changed, removed, reused, created, renamed or merged; that a name, rename or merge was refused, by rule; that a save failed | The name typed, the normalised key derived from it, and how many deliveries a merge moved |
| `expenses` | That an expense was recorded, updated or deleted, which **category** it was, whether a note exists, and that a write was refused by rule or failed | The amount, the date the money was spent, and any word of the note |
| `fuel` | That a shift's fuel assumptions were recorded, updated or removed, which rule refused a pair, and that a write failed | The miles per gallon, the gas price, the estimated gallons, the estimated fuel cost, the estimated net, and which shift any of it was about |
| `settings` | That a vehicle profile was added, changed or removed, that the selected vehicle changed, that a current gas price was recorded or removed, which rule refused one, and that a write failed | A vehicle's name, its miles per gallon, and the gas price. A name is free text the driver typed, which this project keeps out of the logs wherever it appears |
| `intents` | Which action a system surface asked for, that it started or ended a shift, started a delivery or recorded an event, and which rule refused it | When any of it happened, and anything the driver said: the intents take no dictated value at all |
| `live-activity` | That the shift's card was started, adopted, ended or refused by the system, and that a reading for it failed | Any figure it displayed (the working time, the recorded mileage, a delivery count), and when any of it happened |
| `persistence` | That the store opened or failed to open, a migration's structural counts, a failed read; that an unsaved entry was discarded and the name of the reason, and how many a launch discarded | Anything an unsaved entry held (its amount, date, category or note) and which record it was for |
| `export` | That a file was written, for which scope and in which format, and how many shifts went into it; that an export was refused, by rule; that a write failed | Anything in the file — a date worked, an amount, a place, a distance — and the path it was written to |

Nine deliberate silences are worth stating.

**Mileage is not logged at all.** The calculation reads coordinates and produces a trip metric, and
neither belongs in a log. There is no failure it can report, because an unmeasurable route is a
normal result shown to the driver, so a log line would only record how far somebody drove.

**Derived rates are not logged**, for the same reason. An hourly rate is an earnings figure and a
per-mile rate is an earnings figure over a trip metric, and an unavailable rate is a normal result
rather than a failure.

**Pickup waits are not logged either** — not an individual wait, not a median, not a sample count and
not when a sample was recorded. How long a named driver waits at a named place is work-performance
data about a real person, and there is no failure to report: a place with too little history is a
normal result the screen states in words. Deriving a place's history writes nothing and records
nothing.

**A stretch recorded parked is logged the way a pause is: that one happened, and never when.** The
minutes a driver spends inside a shop are the same kind of statement about their day a break is, and
the log records the transition and the rule that refused one. The count and the duration a completed
shift states are derived from the rows every time they are read, and reach no log at all; the export
carries them because the driver asked for the file.

**The Park and Resume pickup workflow logs which rule it applied and nothing about which delivery.**
A line says that an arrival or a pickup was recorded automatically, that one was not, or that two
deliveries were in progress with stacked orders off, and taking a step back logs only the state the
delivery returned to. Never a delivery's number or identifier, never the delivery a parked stretch
was for, never an instant and never how long the driver was inside. The stored association is not
exported.

**A deletion records nothing about the shift.** Not when it ran, not what it earned, not how far it
went. A deletion is the last moment to start writing a driver's history into a log.

**An export records nothing about what it exported, and no path.** The log says a week was exported
as CSV and how many shifts it held. It does not say which week, what those shifts earned, how far
they went, or where on the device the file landed — a path names a location on someone's phone and
tells a reader nothing they can act on.

**A recorded cost is logged only as a category.** Not the amount, not the day money was spent, and
not a word of the note. A note is free text the driver typed, and a date and an amount together are
a description of their spending. The category is a fixed word from a closed set, chosen in code, so
it cannot accidentally become the value. Nothing about a period's expense total, its split by
category or the net after it is logged at all: every one of those is a derived figure that is a
normal result rather than a failure, exactly as a rate is.

**A fuel assumption is logged as an event and never as a figure.** Not the miles per gallon, not the
gas price, and nothing derived from them. Its own category rather than `earnings` or `expenses`,
because it is neither: an estimated fuel cost is not money the driver received and not a cost they
recorded paying. A gas price is also a statement about where and when somebody fills up, and a fuel
economy is a description of their vehicle, so both are exactly the kind of value this project keeps
out of its logs. As with a recorded cost, nothing about the estimate itself is logged at all: every
part of it is a derived figure and a normal result rather than a failure.

**An action performed by voice records no time.** The log says a shift was started from an intent,
not when. When a driver starts and stops work is their schedule, and a category that exists partly to
make an off-screen write auditable would otherwise become the most convenient place to read one off.

**The Live Activity's log holds none of the card's contents.** It says a card was started, adopted or
ended, which is what makes the surface auditable, and never what was on it. A category recording the
figure a driver was shown would be a second copy of their shift, arriving once every time it changed.

**A merge records nothing about what it moved.** The log says two pickup places were merged, and not
which two or how many deliveries changed hands. A count of a driver's pickups at one place is work
history, which is the thing this category exists to keep out.

The word naming an earnings or pickup-place operation is a `StaticString` chosen in code, so it
cannot accidentally become the value; where a pickup log line has two forms, they are two literals
rather than one interpolated word. A test asserts that every capture rejection reason is a plain rule
name rather than a candidate position.

## Synthetic data everywhere

Every coordinate, amount, route and business name in this repository is invented. Tests, previews,
fixtures, documentation and screenshots use `SyntheticRoute`, which builds offsets from a
round-number origin rather than from anywhere anyone has driven, amounts chosen to be obviously
fictional, pickup places such as `Nowhere Noodles` and `Example Diner` that name no real business,
and expense notes describing nothing that happened.

The debug-only `-dashpilot-seeded-history` launch argument opens an in-memory store holding that
same synthetic history, which is how a measured route and the rates over it are reachable in a UI
test and in a screenshot without recording a real drive.

Real user data is never committed, and `context.md`, the owner's local working notes, is excluded
from Git for the same reason.

## What is not claimed

DashPilot does not claim encryption beyond what iOS provides for app storage, does not claim
anonymisation, and does not claim that any of this has been independently audited. It claims exactly
one thing: the data is on the device, because there is nowhere else for it to go.
