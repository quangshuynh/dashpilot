import SwiftUI

/// Presentation only. All shift actions and session services belong to the shell.
struct WorkWorkspace: View {
    let activeShift: Shift?
    let routeReading: ActiveRouteReading
    let pickupWorkflow: PickupWorkflowFeedback?
    let currentWeek: HistoryWeek?
    let now: Date
    let focusRequest: WorkFocusRequest?
    @Binding var transientUndo: TransientUndo?
    @Binding var pendingEarningsConfirmation: PendingDeliveryEarningsConfirmation?
    let startShift: () -> Void
    let resumeShift: () -> Void
    let park: () -> Void
    let resumeDriving: () -> Void
    let pauseShift: () -> Void
    let endShift: () -> Void
    let undoPickupWorkflowStep: () -> Void
    let takeBackTransientUndo: () -> Void
    let exportAllHistory: () -> Void

    @Environment(LocationTrackingService.self) private var routeCapture
    @State private var handledFocusRequest: WorkFocusRequest?
    @State private var activeReview: ActiveDeliveryReview?

    /// The shift End Shift is asking about, while the question is open.
    ///
    /// Held here rather than in the row that draws End, for the reason
    /// ``activeReview`` is: a row the list redraws must not take an open
    /// question with it.
    @State private var shiftAwaitingEnd: Shift?

    var body: some View {
        ScrollViewReader { proxy in
            List {
                #if DEBUG
                if let activeShift, LaunchArgument.isPresent(LaunchArgument.liveActivityPreview) {
                    LiveActivityPreviewSection(shift: activeShift)
                }
                #endif

                Section {
                    if let activeShift {
                        ActiveShiftPanel(
                            shift: activeShift,
                            routeReading: routeReading,
                            resume: resumeShift,
                            park: park,
                            resumeDriving: resumeDriving,
                            pickupWorkflow: pickupWorkflow.flatMap { $0.describes(activeShift) ? $0 : nil },
                            undoPickupWorkflowStep: undoPickupWorkflowStep
                        )
                    } else {
                        StartShiftPanel(start: startShift)
                    }
                }
                .id(WorkFocusRequest.Destination.activeShift)

                if let activeShift {
                    Section {
                        // A paused shift is one the driver has said they are not
                        // working, and a delivery started on it would be time
                        // the app is simultaneously reporting as not worked. The
                        // control is replaced by the reason rather than removed,
                        // so the section does not silently vanish.
                        if activeShift.isPaused {
                            Text("Deliveries are not recorded while the shift is paused. Resume the shift to start one.")
                                .dashFont(.body)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("pausedDeliveryNotice")
                        } else {
                            DeliveryControlPanel(
                                shift: activeShift,
                                transientUndo: $transientUndo,
                                pendingEarningsConfirmation: $pendingEarningsConfirmation,
                                review: { activeReview = $0 }
                            )
                        }
                    } header: {
                        Text("Deliveries")
                    } footer: {
                        Text("DashPilot records only what you tap. It is not connected to any delivery platform.")
                    }

                    // Below the deliveries: Pause and End are tapped once a
                    // shift, and the vehicle and capture lines are context.
                    Section {
                        ActiveShiftControlsPanel(
                            shift: activeShift,
                            routeReading: routeReading,
                            captureState: routeCapture.state,
                            pause: pauseShift,
                            end: { requestEnd(of: activeShift) }
                        )
                    } header: {
                        Text("Shift")
                    }
                }

                Section {
                    LocationAuthorizationPanel()
                } header: {
                    Text("Location")
                }

                CurrentWeekHistorySection(week: currentWeek, now: now) {
                    exportAllHistory()
                }
                .id(WorkFocusRequest.Destination.history)
            }

            .safeAreaInset(edge: .bottom) {
                if let transientUndo, activeShift?.lifecycleState == .running {
                    TransientUndoBar(undo: transientUndo, perform: takeBackTransientUndo)
                }
            }
            .safeAreaBar(edge: .bottom) {
                if let activeShift, activeShift.lifecycleState == .running {
                    DeliveryEntryBar(shift: activeShift)
                }
            }
            .dashCanvas()
            .navigationTitle("Work")
            .workspaceDestinations()
            .navigationDestination(for: Shift.self) { shift in
                CompletedShiftDetailView(shift: shift)
            }
            .onChange(of: focusRequest) { _, _ in revealRequestedSection(using: proxy) }
            .onAppear { revealRequestedSection(using: proxy) }
        }
        // The question End Shift asks, attached to the whole screen rather
        // than to the button, so it survives the row redrawing. It is an alert
        // because an alert always shows both choices: on iOS 26 a confirmation
        // dialog opens as a popover on the iPhone and leaves out its cancel
        // button, and Keep Shift Running is the question's explicit way back.
        .alert(
            ShiftEndConfirmation.title,
            isPresented: isConfirmingEnd,
            presenting: shiftAwaitingEnd
        ) { shift in
            Button(ShiftEndConfirmation.confirmTitle, role: .destructive) {
                shiftAwaitingEnd = nil
                endShift()
                // Only once the store says it ended: a refusal is said by
                // the shell's own alert.
                if shift.lifecycleState == .ended {
                    LifecycleAnnouncement.shiftEnded.post()
                }
            }
            .accessibilityIdentifier("confirmEndShiftButton")
            Button(ShiftEndConfirmation.keepTitle, role: .cancel) {
                shiftAwaitingEnd = nil
            }
            .accessibilityIdentifier("keepShiftRunningButton")
        } message: { _ in
            Text(ShiftEndConfirmation.message)
        }
        // A shift ended from somewhere else, the Lock Screen or a shortcut,
        // leaves nothing to ask about.
        .onChange(of: activeShift?.id) { _, _ in shiftAwaitingEnd = nil }
        // Keep review state outside the List's recycled row. A row refresh
        // must not discard navigation, typing, or a question waiting for its
        // answer, such as the one Remove asks in a delivery's editors.
        .sheet(item: $activeReview) { review in
            if let activeShift {
                switch review {
                case .grouping: OfferCorrectionView(shift: activeShift)
                case .stack: StackEditorView(shift: activeShift)
                case .recovery: DeliveryRecoveryView(shift: activeShift)
                case .pickupPlace(let id):
                    if let numbered = inProgressDelivery(id, of: activeShift) {
                        PickupPlaceEditor(numbered: numbered)
                    }
                case .expectedEarnings(let id):
                    if let numbered = inProgressDelivery(id, of: activeShift) {
                        DeliveryExpectedEarningsEditor(numbered: numbered)
                    }
                }
            }
        }
        // A delivery finished or cancelled from somewhere else, the Lock
        // Screen or a shortcut, leaves nothing to edit, so its editor closes as
        // it did when the delivery's card presented it.
        .onChange(of: reviewedDeliveryIsInProgress) { _, isInProgress in
            if !isInProgress { activeReview = nil }
        }
    }

    /// The delivery a delivery editor is open for, while it is still in
    /// progress on this shift, with the number its card shows.
    private func inProgressDelivery(_ id: UUID, of shift: Shift) -> NumberedDelivery? {
        shift.numberedActiveDeliveries.first { $0.id == id }
    }

    /// Whether the delivery an editor is open for is still in progress. True
    /// while no delivery editor is open, so nothing is read for one.
    private var reviewedDeliveryIsInProgress: Bool {
        guard let id = activeReview?.deliveryID else { return true }
        guard let activeShift else { return false }
        return inProgressDelivery(id, of: activeShift) != nil
    }

    private func revealRequestedSection(using proxy: ScrollViewProxy) {
        guard let focusRequest, focusRequest != handledFocusRequest else { return }
        proxy.scrollTo(focusRequest.destination, anchor: .top)
        handledFocusRequest = focusRequest
    }

    /// End Shift's first press: the question when the end would be accepted,
    /// and the refusal at once when it would not.
    ///
    /// The rule is ``ShiftService/ensureEndable(_:)``, the one the end itself
    /// and the Lock Screen's first End tap apply, so a driver is never asked to
    /// confirm an end that would then be refused. A refused end goes straight
    /// to the shell's own End, which says why exactly as it always has; nothing
    /// is written either way until the driver answers.
    private func requestEnd(of shift: Shift) {
        do {
            try ShiftService.ensureEndable(shift)
            shiftAwaitingEnd = shift
        } catch {
            endShift()
        }
    }

    private var isConfirmingEnd: Binding<Bool> {
        Binding(
            get: { shiftAwaitingEnd != nil },
            set: { isShowing in if !isShowing { shiftAwaitingEnd = nil } }
        )
    }
}

/// What Work's one review sheet shows.
///
/// A delivery's editors name the delivery they edit rather than holding it,
/// so the sheet always shows the delivery as the store has it, and closes
/// once that delivery is no longer in progress.
nonisolated enum ActiveDeliveryReview: Hashable, Identifiable {
    case grouping, stack, recovery
    /// One delivery's pickup place, opened from its card.
    case pickupPlace(UUID)
    /// One delivery's expected pay, opened from its card.
    case expectedEarnings(UUID)

    var id: Self { self }

    /// The delivery an editor is open for; `nil` for the reviews of the
    /// whole shift.
    var deliveryID: UUID? {
        switch self {
        case .pickupPlace(let id), .expectedEarnings(let id): return id
        case .grouping, .stack, .recovery: return nil
        }
    }
}
