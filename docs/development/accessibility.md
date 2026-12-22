# Accessibility

DashPilot uses native SwiftUI navigation, controls and semantic colors. Accessibility is part of
completion, including the meaning and coverage of a figure, not just whether its text fits.

## Reading and operating

- Home, Work and Money are native tabs with separate navigation stacks and Settings toolbar access.
- Onboarding has scrolling pages, decorative artwork hidden from VoiceOver, a spoken step count,
  reachable Skip or Close, and focus on the title after a page change. Reduce Motion disables its
  animated button transitions. Completion remains version 1 under `onboarding.completedVersion`.
- Important financial elements identify their metric, amount or unavailable state, units and
  contributing coverage. Missing shift gross in detail names the metric rather than just saying
  that no amount was recorded. USD is fixed; locale affects formatting, not currency.
- Money and Insights stack values at accessibility text sizes. Home uses the same bounded fitting
  for monetary figures so cents stay attached to the amount. Qualifiers retain Dynamic Type.
- Insights has exact selected-week values and **Read All Weekly Values**. At accessibility text
  sizes these replace charts. Native week controls do not require chart gestures; vertical
  scrolling is not chart selection. Zero, missing and partial coverage also have text explanations.
- Park and Pause retain different labels and effects. Delivery controls name their subject, stacked
  deliveries remain separate, and destructive changes use native confirmations. Undo remains
  available across workspace tabs for its existing active-scene window.

See the [design system](design-system.md), [financial semantics](../product/earnings-and-metrics.md)
and [Insights](../product/insights.md) for the shared behavior.

## Shift and delivery lifecycle controls

The running shift is the one screen a driver may use while working, so its controls follow these
rules. The wording lives in the domain (`ShiftControl`, `ShiftEndConfirmation`, `DeliveryAction`,
`NumberedDelivery`, `DeliveryEntryControl`, `DeliveryReviewControl`, `UnavailableControlHint` and
`LifecycleAnnouncement`) and is pinned by `ShiftControlWordingTests`,
`DeliveryControlWordingTests` and `DeliveryWordingTests`.

- **Name, consequence, voice command.** Each shift control has a spoken name that contains its
  printed title (`Park vehicle`, `Pause shift`), a hint that says what pressing it does, and Voice
  Control input labels that start with the printed title. Where the spoken name is worded
  differently from the print (a step's `Delivered` is heard as `Mark delivery completed`, a
  reminder's `Mark Delivery 2 Picked Up`, the offer sheet's `Start 3 Deliveries`, the grouping
  corrections), the printed words are an input label, so `Tap Delivered` works by voice.
- **Park is not Pause.** Park is titled `Park Vehicle` in the app, on the Lock Screen card and in the
  shortcuts. Its name is about the vehicle and its hint says the shift keeps running and working
  time keeps counting; Pause is about the shift and its hint says working time stops. No input label
  is shared between them.
- **Asked before anything is destroyed.** `End Shift` asks `End This Shift?` with a destructive
  `End Shift` and `Keep Shift Running`, only when the end would be accepted: a shift with a delivery
  in progress is refused at once, by `ShiftService.ensureEndable`. The question is an alert, because
  iOS 26 opens a confirmation dialog on the iPhone as a popover and leaves out its cancel button, and
  the way back has to be shown and named. `Remove Pickup Place` and
  `Remove Expected Pay` ask a question naming what goes and from which delivery. Cancelling a
  delivery already asked `Cancel Delivery 2?`.
- **Said once it is recorded.** VoiceOver hears a short, high-priority announcement after a change
  the driver asked for has been written: a shift started, paused, resumed or ended, the vehicle
  parked or driving again, a delivery started, a step recorded (with where its Undo is), a delivery
  cancelled, and a stack edited. A refusal shown in an alert is not announced as well, because the
  alert is read out. Two are shown on the screen instead, where focus may not be, and are
  announced: Edit Stack's refusal below its list, and the line saying driving could not be resumed
  after a step.
  No announcement carries an amount, a pickup place, an address or a time.
- **Stacked cards are told apart.** With more than one delivery in progress each card's spoken
  status says its position after its name: `Delivery 3, 2 of 2 in progress, heading to the
  customer`. Each card's status, the offer heading over grouped cards and the shift's status are
  headers, so the headings rotor moves card to card.
- **Full-size targets.** Edit Start, Change, Cancel Delivery N, Undo, Edit Stack, Correct Grouping
  and Reopen a Delivered Delivery carry their 44-point minimum on the label inside the button, with
  a content shape, so the whole drawn row takes the tap rather than only the words.
- **Unavailable says why.** A dimmed control's hint gives the reason: `Not Same Pickup` needs a
  chosen delivery marked same pickup, Merge needs a second pickup place, and Save in the time and
  pause corrections reads the domain's refusal sentence.
- **Large Content Viewer.** `Start Delivery` or `Add Delivery` and `Several` in the pinned bar, which
  is clamped at accessibility1 and shows only a glyph for `Several` at accessibility sizes, show
  their title in the Large Content Viewer on a long press.
- **A double tap records one event.** `RepeatedTapGuard` ignores a second press of Start Shift, of
  Start Delivery or Add Delivery, and of any delivery step within one second of the press that
  acted, because the first press redraws the control or moves another one under the finger.
- **Status is never color alone.** Running, paused and parked each have a symbol and words, and a
  card's state is a symbol and a phrase.
- **Motion.** The lifecycle screens run no custom animation, so Reduce Motion has nothing to
  remove there; system transitions follow the setting.
- **Seeded once.** The pickup place, rename and expected pay editors seed their draft on the first
  appearance only, so nothing typed is replaced by the recorded value.

### Manual checks for the lifecycle

Automated coverage proves labels, Voice Control input labels through the domain tests, frames,
enabled states, confirmations and the repeated-tap guard. Hints and announcements are not readable
through XCTest's public interface: their wording is pinned by unit tests and the views apply it
through one modifier each. The following still need a person, and VoiceOver speech, haptics and
Voice Control need a physical device:

| Check | Simulator | Device |
| --- | --- | --- |
| VoiceOver reads Start Shift, Park Vehicle, Pause Shift, Resume Driving, Resume Shift and End Shift with their hints | Accessibility Inspector | Required |
| Each announcement is heard once after Start, Park, Resume Driving, Pause, Resume, End, a step, Add Delivery, Cancel and an Edit Stack change, and is not cut off by the screen change | Not provable | Required |
| The headings rotor moves card to card with two or three deliveries in progress | Accessibility Inspector | Required |
| Voice Control `Show names` shows the printed titles, and `Tap Delivered`, `Tap Park`, `Tap End Shift` work | Not provable | Required |
| End Shift's question shows both choices on iPad as it does on the phone, where a UI journey asserts them | Screenshot | Recommended |
| AX5: the running shift, a card, End's question and the removal questions are whole and reachable | Screenshot | Recommended |
| Large Content Viewer on Add Delivery and Several at AX3 and above | Not provable | Required |
| Bold Text and Increase Contrast on Park, Pause, End and the cards' states | Screenshot | Recommended |

## Verification matrix

Use synthetic records only. Capture diagnostics outside tracked documentation assets. Retain the
40-journey essential suite; extend relevant journeys instead of adding a screenshot-only suite.

| Configuration | Inspect |
| --- | --- |
| iPhone default light and dark | All welcome pages, Home, active Work, Money, Insights, Settings and a historical detail |
| Narrow iPhone at AX5 | Scroll all welcome pages, reach Back and finish, keep exact amounts readable, operate week controls and corrections |
| Bold Text and Increase Contrast | Financial labels, blue actions, unavailable text, selection and focus indicators |
| Reduce Motion | Button-driven welcome transitions and unchanged navigation usability |
| iPad | Width, native tab placement, sheets, readable values and welcome controls |
| VoiceOver on physical hardware | Reading order, focus after navigation, spoken units and coverage, lifecycle controls and confirmation recovery |

XCTest label and hit-target assertions are useful evidence, but do not establish actual spoken
VoiceOver behavior or physical driving usability. Simulator screenshots do not prove contrast in
sunlight, battery cost, route continuity or chart frame performance. Keep these limits explicit in
any verification report.

## Known limits

The Live Activity caps Dynamic Type at xLarge. The pinned delivery-entry bar caps it at
accessibility1. These constraints need a focused hardware usability review before release.
Route measurement in completed-shift detail still runs on the main actor; addressing it requires a
separate bounded performance interval. No physical-device VoiceOver certification is claimed.
