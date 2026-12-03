import SwiftUI

/// The top block: a title with a small accessory glyph, one large value, and a
/// status column on the right (icon, status, detail).
///
/// Weather uses it as "Bruxelles ➤ / 7° / ☁ Nuageux / ↑ 12° ↓ 7°".
public struct HeaderSummary: View {
    @Environment(\.glassMenuTheme) private var theme
    private let title: String
    private let titleAccessory: PanelIcon
    private let value: String
    private let statusIcon: PanelIcon
    private let statusTitle: String
    private let statusDetail: String?

    public init(
        title: String,
        titleAccessory: PanelIcon = .none,
        value: String,
        statusIcon: PanelIcon = .none,
        statusTitle: String,
        statusDetail: String? = nil
    ) {
        self.title = title
        self.titleAccessory = titleAccessory
        self.value = value
        self.statusIcon = statusIcon
        self.statusTitle = statusTitle
        self.statusDetail = statusDetail
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(theme.fonts.title)
                        .lineLimit(1)
                    PanelIconView(titleAccessory, size: 9)
                }
                Text(value)
                    .font(theme.fonts.heroValue)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.smooth, value: value)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                PanelIconView(statusIcon, size: 17)
                    .frame(height: 22)
                Text(statusTitle)
                    .font(theme.fonts.detail)
                    .lineLimit(1)
                if let statusDetail {
                    Text(statusDetail)
                        .font(theme.fonts.detail)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, theme.horizontalPadding)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }
}
