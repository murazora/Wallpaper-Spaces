import SwiftUI

struct FilterButton: View {
    @Binding var visible: Bool
    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) { visible.toggle() }
        } label: {
            Label("筛选结果", systemImage: "line.3.horizontal.decrease")
        }.accessibilityLabel("筛选结果").help(visible ? "收起筛选栏" : "展开筛选栏")
            .tint(visible ? Color.accentColor : nil)
    }
}

private struct FilterSection<Content: View>: View {
    let title: String
    @State private var expanded: Bool
    private let content: Content
    init(_ title: String, expanded: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title
        _expanded = State(initialValue: expanded)
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                withAnimation(.easeInOut(duration: 0.13)) { expanded.toggle() }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "arrowtriangle.down.fill").font(.system(size: 9))
                        .rotationEffect(.degrees(expanded ? 0 : -90)).foregroundStyle(.secondary)
                    Text(title).fontWeight(.semibold)
                    Spacer()
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityValue(expanded ? "已展开" : "已收起")
            if expanded { content.padding(.leading, 16) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FilterResults: View {
    @Binding var filters: WallpaperFilters
    var isLibrary = false
    var favorites: Binding<Bool>?
    let reset: () -> Void
    typealias Options = WallpaperFilters

    private func binding(_ group: WritableKeyPath<Options, Set<String>>, _ value: String) -> Binding<Bool> {
        Binding(get: { filters[keyPath: group].contains(value) }, set: { on in
            var updated = filters
            if on { updated[keyPath: group].insert(value) }
            else { updated[keyPath: group].remove(value) }
            filters = updated
        })
    }
    private func setGroup(_ group: WritableKeyPath<Options, Set<String>>, values: [String], all: Bool) {
        var updated = filters
        if all { updated[keyPath: group].formUnion(values) }
        else { updated[keyPath: group].subtract(values) }
        filters = updated
    }

    private func choices(_ title: String, _ group: WritableKeyPath<Options, Set<String>>, _ values: [String]) -> some View {
        HStack(spacing: 6) {
            if !title.isEmpty { Text(title).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
            Button("全部") { setGroup(group, values: values, all: true) }
            Button("无") { setGroup(group, values: values, all: false) }
        }.buttonStyle(.link).font(.caption)
    }

    private func specific(_ key: String, _ text: String, _ icon: String, _ tint: Color) -> some View {
        Toggle(isOn: binding(\.only, key)) {
            HStack(spacing: 5) {
                Image(systemName: icon).frame(width: 15).foregroundStyle(tint)
                Text(text)
            }
        }
    }

    private var onlyGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            specific("Approved", "已认证", "trophy.fill", .green)
            if let favorites {
                Toggle(isOn: favorites) {
                    HStack(spacing: 5) {
                        Image(systemName: "heart.fill").frame(width: 15).foregroundStyle(.pink)
                        Text("我的收藏")
                    }
                }
            }
            specific("Mobile", "兼容移动设备", "iphone", .orange)
            Toggle("音频响应", isOn: binding(\.only, "Audio responsive"))
            Toggle("可自定义", isOn: binding(\.only, "Customizable"))
        }.padding(.horizontal, 12).padding(.top, 15).padding(.bottom, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                Rectangle().stroke(.separator, lineWidth: 1)
                    .overlay(alignment: .topLeading) {
                        Text("仅显示").padding(.horizontal, 5).background(Color(nsColor: .windowBackgroundColor))
                            .offset(x: 8, y: -9)
                    }
            }.padding(.top, 7)
    }

    private func sizeLabel(_ size: String) -> String {
        if size.hasSuffix("Standard Definition") { return "标准清晰度" }
        if size == "Other resolution" { return "其他分辨率" }
        if size == "Dynamic resolution" { return "动态分辨率" }
        let dimensions = size.split(separator: " ").suffix(3).joined()
        return dimensions + (dimensions == "1920x1080" ? " · Full HD" : dimensions == "3840x2160" ? " · 4K" : "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button(action: reset) {
                    Label("重置筛选条件", systemImage: "arrow.triangle.2.circlepath")
                        .frame(maxWidth: .infinity).padding(.vertical, 3)
                }.buttonStyle(.borderedProminent)
                onlyGroup
                FilterSection("类型") {
                    ForEach(Options.types.indices, id: \.self) { i in
                        Toggle(Options.typeLabels[i], isOn: binding(\.types, Options.types[i]))
                            .disabled(isLibrary && Options.types[i] == "Application")
                    }
                }
                if !isLibrary {
                    FilterSection("类别") {
                        Toggle("壁纸", isOn: binding(\.categories, "Wallpaper"))
                        Toggle("预设", isOn: binding(\.categories, "Preset"))
                    }
                }
                FilterSection("年龄分级") {
                    ForEach(FRAgeRating.options, id: \.rawValue) { option in
                        Toggle(option.label, isOn: Binding(get: { filters.ratings.contains(option) }, set: { on in
                            var updated = filters
                            if on { updated.ratings.insert(option) } else { updated.ratings.remove(option) }
                            filters = updated
                        })).help(option.tag)
                    }
                }
                FilterSection("分辨率") {
                    ForEach(Options.resolutions.indices, id: \.self) { index in
                        let group = Options.resolutions[index]
                        if !group.0.isEmpty { choices(group.0, \.sizes, group.1) }
                        ForEach(group.1, id: \.self) { key in
                            Toggle(sizeLabel(key), isOn: binding(\.sizes, key))
                        }
                    }
                }
                if isLibrary {
                    FilterSection("来源") {
                        ForEach(Options.sources, id: \.self) { key in
                            Toggle(key, isOn: binding(\.sources, key))
                        }
                    }
                }
                FilterSection("标签") {
                    choices("", \.genres, Options.genres)
                    ForEach(Options.genres.indices, id: \.self) { index in
                        Toggle(Options.genreLabels[index], isOn: binding(\.genres, Options.genres[index]))
                    }
                }
            }
            .toggleStyle(.checkbox).lineLimit(1)
            .padding(.horizontal, 15).padding(.vertical, 16)
        }
        .frame(width: 214).background(Color(nsColor: .windowBackgroundColor))
        .transition(.move(edge: .leading).combined(with: .opacity))
    }
}
