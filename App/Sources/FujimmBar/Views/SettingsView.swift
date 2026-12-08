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
        .onAppear(perform: read)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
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
    }
}
