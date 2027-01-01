import SwiftUI

struct ScheduleEditor: View {
    @ObservedObject var player: WallpaperViewModel
    let candidate: String?
    @Environment(\.dismiss) private var dismiss
    @State private var draft: DesktopSchedule
    @State private var editing = false
    @State private var error: String?
    @State private var deletion: DesktopSchedule?
    private let initial: DesktopSchedule

    init(player: WallpaperViewModel, candidate: String?, now: Date = Date()) {
        self.player = player
        self.candidate = candidate
        let today = Calendar.current.dateComponents([.hour, .minute], from: now)
        let minute = (((today.hour ?? 0) * 60 + (today.minute ?? 0)) / 15 + 1) * 15 % 1440
        let entry = DesktopSchedule(minute: minute, days: DesktopSchedule.everyday, targets: player.targets,
                                    action: candidate.map(DesktopSchedule.Action.wallpaper) ?? .system)
        initial = entry
        _draft = State(initialValue: entry)
    }

    private var profile: DesktopProfile? {
        guard case .profile(let id) = draft.action else { return nil }
        return player.profiles.first { $0.id == id }
    }
    private var scope: Set<String> { profile?.targets ?? draft.targets }

    // Anchor the picker to an arbitrary UTC day so a clock change today
    // cannot make a time on another weekday impossible to enter.
    private var time: Binding<Date> {
        Binding(get: { Date(timeIntervalSinceReferenceDate: Double(draft.minute * 60)) },
                set: { draft.minute = (Int($0.timeIntervalSinceReferenceDate / 60) % 1440 + 1440) % 1440 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("定时切换").font(.title2.bold())
                if let next = player.nextScheduleLabel() {
                    Text(next).font(.callout.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    DatePicker("时间", selection: time, displayedComponents: .hourAndMinute)
                        .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
                        .fixedSize()
                    Picker("切换到", selection: $draft.action) {
                        if let candidate {
                            Text("已选壁纸 · " + player.scheduleTitle(.wallpaper(candidate)))
                                .tag(DesktopSchedule.Action.wallpaper(candidate))
                        }
                        if case .wallpaper(let folder) = draft.action, folder != candidate {
                            Text(player.scheduleTitle(draft.action)).tag(draft.action)
                        }
                        Text("系统壁纸").tag(DesktopSchedule.Action.system)
                        if !player.profiles.isEmpty {
                            Divider()
                            ForEach(player.profiles) { saved in
                                Text("方案 · " + saved.name).tag(DesktopSchedule.Action.profile(saved.id))
                            }
                        }
                    }.lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text("重复").padding(.trailing, 3)
                    ForEach(DesktopSchedule.dayOrder, id: \.self) { day in
                        Toggle(isOn: membership(day, in: $draft.days)) {
                            Text(DesktopSchedule.dayNames[day]).frame(width: 18)
                        }.toggleStyle(.button).accessibilityLabel("星期" + DesktopSchedule.dayNames[day])
                    }
                    Spacer(minLength: 2)
                    Group {
                        Button("每天") { draft.days = DesktopSchedule.everyday }
                        Button("周一至五") { draft.days = DesktopSchedule.workdays }
                        Button("周末") { draft.days = DesktopSchedule.weekend }
                    }.buttonStyle(.link)
                }
                HStack(spacing: 10) {
                    if let profile {
                        Text(DesktopProfile.scope(profile.targets, in: player.layout) + " · 跟随方案")
                            .lineLimit(1).foregroundStyle(.secondary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(player.layout.spaces) { space in
                                    Toggle(space.name, isOn: membership(space.id, in: $draft.targets))
                                        .toggleStyle(.checkbox)
                                }
                            }.padding(.vertical, 3)
                        }
                    }
                    Spacer(minLength: 0)
                    if editing { Button("取消编辑", action: reset) }
                    Button(editing ? "保存修改" : "添加定时", action: save)
                        .buttonStyle(.borderedProminent)
                        .disabled(scope.isEmpty || draft.days.isEmpty)
                }
            }.padding(14).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                .wallpaperChange(of: draft) { _ in error = nil }
            if let error {
                Text(error).foregroundStyle(.red).font(.callout).lineLimit(2).help(error)
            }
            if player.schedules.isEmpty {
                WallpaperEmptyState("还没有定时", systemImage: "clock",
                    description: Text("在壁纸库选中一张壁纸，或使用保存的桌面方案。"))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(player.schedules) { entry in
                            row(entry)
                            Divider()
                        }
                    }
                }
            }
            Divider()
            HStack {
                Image(systemName: "moon.zzz").foregroundStyle(.secondary)
                Text("按本地时间执行。唤醒、重新启动应用或继续播放时，每个桌面只补上最近一次切换。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(22).frame(width: 596, height: 510)
        .alert("删除这条定时？", isPresented: Binding(get: { deletion != nil },
            set: { if !$0 { deletion = nil } }), presenting: deletion) { entry in
            Button("删除", role: .destructive) {
                player.removeSchedule(entry.id)
                if draft.id == entry.id { reset() }
            }
            Button("取消", role: .cancel) {}
        } message: { entry in
            Text(entry.timeLabel + " · " + player.scheduleTitle(entry.action) + "，当前桌面保持不变。")
        }
    }

    private func row(_ entry: DesktopSchedule) -> some View {
        HStack(spacing: 14) {
            Text(entry.timeLabel).font(.title2.monospacedDigit()).foregroundStyle(entry.enabled ? .primary : .secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(player.scheduleTitle(entry.action)).font(.headline).lineLimit(1)
                Text(entry.repeatLabel + " · " + DesktopProfile.scope(entry.targets, in: player.layout))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                if let issue = player.scheduleIssues[entry.id] {
                    Text("上次未切换 · " + issue).font(.caption).foregroundStyle(.orange).lineLimit(2).help(issue)
                }
            }
            Spacer()
            Toggle("启用", isOn: Binding(get: { entry.enabled }, set: { enabled in
                var changed = entry
                changed.enabled = enabled
                if let issue = player.saveSchedule(changed) { error = issue }
                else {
                    if draft.id == entry.id { draft.enabled = enabled }
                    error = nil
                }
            })).toggleStyle(.switch).controlSize(.small).labelsHidden().accessibilityLabel("启用 \(entry.timeLabel) 的定时")
            Button("编辑") { draft = entry; editing = true; error = nil }
            Button { deletion = entry } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless).accessibilityLabel("删除 \(entry.timeLabel) 的定时")
        }
        .padding(.horizontal, 4).padding(.vertical, 10)
    }

    private func membership<T: Hashable>(_ value: T, in values: Binding<Set<T>>) -> Binding<Bool> {
        Binding(get: { values.wrappedValue.contains(value) }, set: { on in
            if on { values.wrappedValue.insert(value) } else { values.wrappedValue.remove(value) }
        })
    }

    private func save() {
        var entry = draft
        entry.targets = scope
        if let problem = player.saveSchedule(entry) { error = problem }
        else { reset() }
    }

    private func reset() {
        draft = DesktopSchedule(minute: initial.minute, days: initial.days, targets: player.targets, action: initial.action)
        editing = false
        error = nil
    }
}
