import AppKit

/// What to ask before ejecting a card that holds something the backup does
/// not. Ejecting is the step before formatting in the camera, so this follows
/// the CLI's eject gate: files to copy, files fujimm does not copy and folders
/// it could not read all count.
struct EjectQuestion: Hashable, Sendable {
    /// What to offer instead of ejecting.
    enum Remedy: Hashable, Sendable {
        case backUp
        /// For what fujimm does not copy: the user has to.
        case showInFinder
    }

    var title: String
    var detail: String
    var remedy: Remedy

    /// Nil when there is nothing to ask: not a card, a card that is entirely
    /// in the backup, or one that was never mounted here and so says nothing.
    init?(_ device: PanelDevice) {
        guard let card = device.card else { return nil }
        // An unmounted card, or one being checked again, is what it was the
        // last time it was checked.
        let isCurrent = device.isMounted && card.state != .checking
        let known = isCurrent ? card.state : card.figures.map(BackupState.init(figures:))
        switch known {
        case .backedUp?, .empty?:
            return nil
        case .backedUpExcept(_, let leftovers)?:
            title = "“\(device.name)” still holds \(Fmt.files(leftovers.files))."
            detail = "\(leftovers.explanation). Copy them yourself before the card is formatted in the camera."
            remedy = .showInFinder
        case .notBackedUp?, .partial?, .importing?:
            title = "“\(device.name)” holds files that are not backed up."
            detail = "Ejecting does not delete anything, but it usually comes right before formatting the card in the camera."
            remedy = .backUp
        case .checking?, .unknown?, .failed?, nil:
            title = "“\(device.name)” has not been compared with the backup."
            detail = "It may hold files that are only on this card."
            remedy = .backUp
        }
    }
}

@MainActor
enum EjectFlow {
    /// Ejects, after asking when there is something to ask.
    static func request(_ device: PanelDevice, store: BarStore) {
        guard let question = EjectQuestion(device) else {
            store.eject(device)
            return
        }

        var choices: [(title: String, action: () -> Void)] = [
            ("Eject Anyway", { store.eject(device) }),
            ("Cancel", {}),
        ]
        if let remedy = remedy(question.remedy, for: device, store: store) {
            choices.insert(remedy, at: 0)
        } else {
            // The first button is the one Return presses.
            choices.reverse()
        }

        let alert = NSAlert()
        alert.messageText = question.title
        alert.informativeText = question.detail
        for choice in choices {
            alert.addButton(withTitle: choice.title).hasDestructiveAction = choice.title == "Eject Anyway"
        }
        NSApp.activate()
        let pressed = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        if choices.indices.contains(pressed) { choices[pressed].action() }
    }

    /// Nil when it cannot be done now: another import is running, the backup
    /// disk is not mounted, or one of the two volumes is on its way out. A
    /// card that is not mounted is mounted first.
    static func remedy(
        _ remedy: EjectQuestion.Remedy, for device: PanelDevice, store: BarStore
    ) -> (title: String, action: () -> Void)? {
        let title: String
        let apply: @MainActor (CardItem) -> Void
        switch remedy {
        case .backUp:
            guard let card = device.card, store.canStartImport(card) else { return nil }
            title = "Back Up First"
            apply = { store.startImport($0.id) }
        case .showInFinder:
            title = device.isMounted ? "Show in Finder" : "Mount and Show in Finder"
            apply = { store.showInFinder(PanelDevice(card: $0)) }
        }
        return (title, {
            if device.isMounted, let card = device.card { apply(card) } else { store.mount(device, then: apply) }
        })
    }
}
