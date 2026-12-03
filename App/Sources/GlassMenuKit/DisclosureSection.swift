import SwiftUI

/// A tinted section header with a chevron that folds the rows below it.
/// Weather's "Other Places ˅".
public struct DisclosureSection<Content: View>: View {
    @Environment(\.glassMenuTheme) private var theme
    @State private var localExpanded: Bool
    private let externalExpanded: Binding<Bool>?
    private let title: String
    private let content: Content

    /// Expansion owned by the caller (to persist it, or drive it from a model).
    public init(_ title: String, isExpanded: Binding<Bool>, @ViewBuilder content: () -> Content) {
        self.title = title
        self.externalExpanded = isExpanded
        self._localExpanded = State(initialValue: isExpanded.wrappedValue)
        self.content = content()
    }

    /// Expansion owned by the section itself.
    public init(_ title: String, initiallyExpanded: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title
        self.externalExpanded = nil
        self._localExpanded = State(initialValue: initiallyExpanded)
        self.content = content()
    }

    private var isExpanded: Bool {
        externalExpanded?.wrappedValue ?? localExpanded
    }

    private func toggle() {
        withAnimation(.snappy(duration: 0.25)) {
            if let externalExpanded {
                externalExpanded.wrappedValue.toggle()
            } else {
                localExpanded.toggle()
            }
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack {
                    Text(title)
                        .font(theme.fonts.sectionHeader)
                        .foregroundStyle(theme.accent)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                }
                .padding(.horizontal, theme.horizontalPadding)
                .frame(height: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                content
                    .transition(.opacity)
            }
        }
    }
}
