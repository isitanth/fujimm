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

            Section("Panel") {
                Picker("Layout", selection: $store.layout) {
                    ForEach(PanelLayout.allCases, id: \.self) { layout in
                        Text(layout.label).tag(layout)
                    }
                }
                Text("Candidates while the design is being chosen. ⌘L in the panel cycles through them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Engine") {
                LabeledContent("Using", value: store.engineDescription)
            }

            Section("Startup") {
                Toggle("Open at login", isOn: .constant(false))
                    .disabled(true)
                Text("Phase 2: needs the bundled .app (SMAppService.mainApp).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .onChange(of: store.verify) { store.savePreferences() }
        .onChange(of: store.ejectAfterImport) { store.savePreferences() }
        .onChange(of: store.layout) { store.savePreferences() }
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
