import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var store: BarStore

    var body: some View {
        Form {
            Section("Backup") {
                LabeledContent("Destination") {
                    HStack {
                        Text(store.destination.path)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button("Choose…", action: chooseDestination)
                    }
                }
                Toggle("Verify every copy (SHA-256)", isOn: $store.verify)
                Toggle("Eject after a clean import", isOn: $store.ejectAfterImport)
                Text("fujimm still refuses to eject a card that holds files it did not copy.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Engine") {
                LabeledContent("Using", value: store.engineDescription)
            }

            Section("Startup") {
                LoginItemSection()
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .onChange(of: store.verify) { store.savePreferences() }
        .onChange(of: store.ejectAfterImport) { store.savePreferences() }
    }

    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = store.destination
        if panel.runModal() == .OK, let url = panel.url {
            store.destination = url
            store.savePreferences()
        }
    }
}

/// "Open at login", wired to SMAppService.mainApp. The toggle shows the
/// system's state, read again each time Settings appears and each time the
/// app comes forward (the user may have just changed it in System Settings),
/// never a stored Bool.
private struct LoginItemSection: View {
    @State private var status: LoginItemStatus?
    @State private var error: String?
    /// Bumped on every switch, so the switch is redrawn from the real state
    /// even when neither the status nor the error changed (a second identical
    /// failure, a register() that leaves .requiresApproval). Without it the
    /// AppKit switch stays drawn where the click left it.
    @State private var revision = 0

    private var row: LoginItemRow {
        LoginItemRow(status: status, placement: .current, error: error)
    }

    var body: some View {
        let row = self.row
        Toggle("Open at login", isOn: Binding(
            get: { row.isOn },
            set: { setEnabled($0) }
        ))
        .disabled(!row.isEnabled)
        .id(revision)
        // A fresh look drops the last error: the user may have fixed its
        // cause in System Settings meanwhile, and the status read now is
        // the answer. Not in read(), which setEnabled calls right after
        // storing the error it means to show.
        .onAppear { error = nil; read() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            error = nil
            read()
        }
        if let note = row.note {
            Text(note)
                .font(.caption)
                .foregroundStyle(row.noteIsError ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        if row.showsApprovalButton {
            Button(LoginItemRow.approvalButtonTitle) { LoginItem.openSystemSettings() }
        }
    }

    private func read() {
        status = LoginItem.currentStatus()
    }

    private func setEnabled(_ enabled: Bool) {
        do {
            try LoginItem.setEnabled(enabled)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        // Back to the real state, whatever happened.
        read()
        revision += 1
    }
}
