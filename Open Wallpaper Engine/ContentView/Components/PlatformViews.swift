import SwiftUI

/// Keep one set of empty-state messages and actions on both sides of the
/// introduction of ContentUnavailableView in Sonoma.
struct WallpaperEmptyState<Title: View, Detail: View, Actions: View>: View {
    private let title: Title
    private let detail: Detail
    private let actions: Actions

    init(@ViewBuilder _ title: () -> Title, @ViewBuilder description: () -> Detail,
         @ViewBuilder actions: () -> Actions) {
        self.title = title()
        self.detail = description()
        self.actions = actions()
    }

    var body: some View {
        if #available(macOS 14, *) {
            ContentUnavailableView { title } description: { detail } actions: { actions }
        } else {
            VStack(spacing: 12) {
                title.font(.title3.weight(.semibold))
                detail.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                actions
            }
            .multilineTextAlignment(.center)
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension WallpaperEmptyState where Title == Label<Text, Image>, Detail == Text, Actions == EmptyView {
    init(_ title: String, systemImage: String, description: Text) {
        self.init { Label(title, systemImage: systemImage) } description: { description } actions: { EmptyView() }
    }
}

extension View {
    @ViewBuilder func wallpaperChange<Value: Equatable>(
        of value: Value, initial: Bool = false, perform: @escaping (Value) -> Void
    ) -> some View {
        if #available(macOS 14, *) {
            self.onChange(of: value, initial: initial) { _, next in perform(next) }
        } else {
            self.onAppear { if initial { perform(value) } }.onChange(of: value, perform: perform)
        }
    }

    @ViewBuilder func dropLabelBackground() -> some View {
        if #available(macOS 26, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self.background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.12)))
        }
    }
}
