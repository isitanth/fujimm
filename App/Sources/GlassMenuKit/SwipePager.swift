import SwiftUI

/// Horizontal pages that follow a two-finger trackpad swipe and snap one page
/// at a time. Mouse users get chevrons; everyone gets page dots.
///
/// ```swift
/// @State private var page = 0
/// SwipePager(count: weeks.count, index: $page) { i in
///     ColumnStrip(items: weeks[i])
/// }
/// ```
///
/// Snapshots (`PanelSnapshot`) render the current page only, because
/// `ImageRenderer` does not draw scroll views.
public struct SwipePager<Page: View>: View {
    public enum Controls: Sendable {
        /// `‹  • • ○  ›` under the pages.
        case bottom
        /// Nothing: the caller draws its own (a month title with chevrons…).
        case none
    }

    @Environment(\.isPanelSnapshot) private var isSnapshot
    @Binding private var index: Int
    private let count: Int
    private let controls: Controls
    private let page: (Int) -> Page

    public init(
        count: Int,
        index: Binding<Int>,
        controls: Controls = .bottom,
        @ViewBuilder page: @escaping (Int) -> Page
    ) {
        self.count = count
        self._index = index
        self.controls = controls
        self.page = page
    }

    private var current: Int { min(max(index, 0), max(count - 1, 0)) }

    public var body: some View {
        if count > 0 {
            VStack(spacing: 6) {
                pages
                if controls == .bottom && count > 1 {
                    PagerControls(count: count, index: current) { go(to: $0) }
                }
            }
        }
    }

    @ViewBuilder
    private var pages: some View {
        if isSnapshot || count == 1 {
            page(current)
        } else {
            // The hidden current page gives the pager its height, so the scroll
            // view never has to guess one inside a self-sizing menu bar window.
            page(current)
                .hidden()
                .overlay { scroller }
        }
    }

    private var scroller: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { i in
                    page(i)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.never)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: Binding<Int?>(
            get: { current },
            set: { if let new = $0 { index = new } }
        ))
    }

    private func go(to i: Int) {
        withAnimation(.snappy(duration: 0.3)) {
            index = min(max(i, 0), count - 1)
        }
    }
}

/// `‹  • • ○  ›`: previous, page dots, next. Usable on its own with any pager.
public struct PagerControls: View {
    private let count: Int
    private let index: Int
    private let go: (Int) -> Void

    public init(count: Int, index: Int, go: @escaping (Int) -> Void) {
        self.count = count
        self.index = index
        self.go = go
    }

    public var body: some View {
        HStack(spacing: 10) {
            PagerChevron(symbol: "chevron.left", enabled: index > 0) { go(index - 1) }
            PageDots(count: count, index: index)
            PagerChevron(symbol: "chevron.right", enabled: index < count - 1) { go(index + 1) }
        }
        .frame(maxWidth: .infinity)
    }
}

/// The dots alone. More than nine pages collapse to "3 / 12".
public struct PageDots: View {
    private let count: Int
    private let index: Int

    public init(count: Int, index: Int) {
        self.count = count
        self.index = index
    }

    public var body: some View {
        if count > 9 {
            Text("\(index + 1) / \(count)")
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        } else {
            HStack(spacing: 5) {
                ForEach(0..<count, id: \.self) { i in
                    Circle()
                        .fill(Color.primary.opacity(i == index ? 0.85 : 0.25))
                        .frame(width: 5, height: 5)
                }
            }
            .animation(.snappy, value: index)
        }
    }
}

/// A small chevron button that dims when there is nowhere to go.
public struct PagerChevron: View {
    @State private var isHovering = false
    private let symbol: String
    private let enabled: Bool
    private let action: () -> Void

    public init(symbol: String, enabled: Bool, action: @escaping () -> Void) {
        self.symbol = symbol
        self.enabled = enabled
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.primary.opacity(isHovering && enabled ? 0.15 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .opacity(enabled ? 1 : 0.3)
        .disabled(!enabled)
        .onHover { isHovering = $0 }
    }
}
