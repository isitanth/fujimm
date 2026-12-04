import Foundation

/// The candidate panels. Same store, same engine, same actions; only the
/// arrangement changes, so any of them can become the app.
///
///   A  Weather    the original: header, gauge, swipeable day strip, lists
///   B  Calendar   a month grid to swipe through, one day in detail
///   C  Filmstrip  one card per shooting day, swiped like photos
///   D  Essential  one verdict, one ring, one button
///   E  Volumes    every removable volume first, backup state on the card
enum PanelLayout: String, CaseIterable, Sendable {
    case weather, calendar, filmstrip, essential, volumes

    var letter: String {
        switch self {
        case .weather: "A"
        case .calendar: "B"
        case .filmstrip: "C"
        case .essential: "D"
        case .volumes: "E"
        }
    }

    var title: String {
        switch self {
        case .weather: "Weather"
        case .calendar: "Calendar"
        case .filmstrip: "Filmstrip"
        case .essential: "Essential"
        case .volumes: "Volumes"
        }
    }

    var label: String { "\(letter) · \(title)" }

    /// `--layout calendar` or `--layout b`.
    static func fromLaunchArguments() -> PanelLayout? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--layout"), i + 1 < args.count else { return nil }
        let value = args[i + 1].lowercased()
        return PanelLayout(rawValue: value) ?? allCases.first { $0.letter.lowercased() == value }
    }
}
