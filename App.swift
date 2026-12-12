import AppKit
import SwiftUI

@main
struct DiskScopeApp: App {
    static func main() {
        if CommandLine.arguments.dropFirst() == ["--scan"] {
            let cleaner = Cleaner()
            let disk = cleaner.disk()
            print("Свободно: \(Cleaner.format(disk.free)) из \(Cleaner.format(disk.capacity))")
            for entry in cleaner.scan() {
                print("\(Cleaner.format(entry.bytes))\t\(entry.target.name)\t\(entry.problem ?? "")")
            }
        } else {
            launch()
        }
    }

    private static func launch() { Self.appMain() }
    private static func appMain() { MainScene.main() }

    var body: some Scene { WindowGroup { ThemedDashboard() } }
}

private struct MainScene: App {
    var body: some Scene {
        Window("Место на диске", id: "disk") { ThemedDashboard() }
            .defaultSize(width: 850, height: 770)
            .windowResizability(.contentMinSize)
    }
}

private enum AppTheme: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }
    var title: String {
        switch self {
        case .system: "Как в macOS"
        case .light: "Светлая"
        case .dark: "Тёмная"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }
}

private struct ThemedDashboard: View {
    @AppStorage("appearance") private var theme: AppTheme = .system

    var body: some View {
        Dashboard(theme: $theme)
            .preferredColorScheme(theme.scheme)
    }
}

private struct Dashboard: View {
    @Binding var theme: AppTheme
    @Environment(\.colorScheme) private var colorScheme
    @State private var search = ""
    @State private var onlyAvailable = false
    @State private var lastScan: Date?
    @FocusState private var searchFocused: Bool
    @State private var disk = Disk()
    @State private var entries = [Entry]()
    @State private var selected = Set<String>()
    @State private var pending = [Entry]()
    @State private var working = false
    @State private var cleaning = false
    @State private var confirm = false
    @State private var result: CleanupResult?

    let cleaner = Cleaner()
    private var dark: Bool { colorScheme == .dark }
    private var accent: Color { dark ? Color(red: 0.72, green: 0.81, blue: 0.98) : Color(red: 0.21, green: 0.34, blue: 0.64) }
    private var muted: Color { .secondary }
    private var warning: Color { dark ? Color(red: 1, green: 0.80, blue: 0.53) : Color(red: 0.49, green: 0.29, blue: 0.03) }
    private var surface: Color {
        dark ? Color(red: 0.082, green: 0.094, blue: 0.133) : Color(red: 0.957, green: 0.969, blue: 0.989)
    }
    private var panel: Color {
        dark ? Color(red: 0.125, green: 0.145, blue: 0.192) : Color(red: 0.895, green: 0.923, blue: 0.968)
    }
    private var visible: [Entry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            (!onlyAvailable || entry.available) &&
            (query.isEmpty || [entry.target.name, entry.target.path, entry.target.detail].contains {
                $0.localizedStandardContains(query)
            })
        }
    }
    private var visibleAvailable: [Entry] { visible.filter(\.available) }
    private var hiddenSelection: Int {
        selected.subtracting(visibleAvailable.map(\.id)).count
    }
    var available: [Entry] { entries.filter(\.available) }
    var chosen: [Entry] { available.filter { selected.contains($0.id) } }
    var chosenBytes: Int64 { chosen.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        VStack(spacing: 0) {
            header
            searchBar
            selectionBar
            if entries.isEmpty && working {
                Spacer()
                ProgressView("Измеряю папки…")
                Spacer()
            } else if visible.isEmpty {
                ContentUnavailableView("Папки не найдены", systemImage: "magnifyingglass",
                    description: Text("Измените поиск или снимите фильтр."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { entry in row(entry) }
                    }
                    .padding(.horizontal, 26)
                }
            }
            if let result { report(result) }
            footer
        }
        .frame(minWidth: 680, minHeight: 540)
        .background(surface)
        .tint(accent)
        .task { if entries.isEmpty && !working { refresh() } }
        .alert("Удалить выбранные файлы?", isPresented: $confirm) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить", role: .destructive) { performCleanup() }
        } message: {
            Text(pending.map(\.target.name).joined(separator: ", ") +
                 "\n\nОценка объёма: \(Cleaner.format(chosenBytes)). Файлы будут удалены без Корзины. При следующей сборке часть файлов создастся или скачается снова.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap(NSImage.init(contentsOf:)) {
                    Image(nsImage: icon)
                        .resizable().frame(width: 38, height: 38)
                        .accessibilityHidden(true)
                }
                Text("Место на диске").font(.system(size: 16, weight: .semibold))
                Spacer()
                Menu {
                    Picker("Оформление", selection: $theme) {
                        ForEach(AppTheme.allCases) { option in
                            Label(option.title, systemImage: option.symbol).tag(option)
                        }
                    }
                } label: { Label("Тема", systemImage: theme.symbol) }
                Button { refresh() } label: { Label("Обновить", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r", modifiers: [.command])
                    .disabled(working)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(disk.capacity > 0 ? Cleaner.format(disk.free) : "—")
                    .font(.system(size: 38, weight: .medium, design: .rounded))
                    .monospacedDigit()
                Text("свободно из \(disk.capacity > 0 ? Cleaner.format(disk.capacity) : "—")")
                    .foregroundStyle(muted)
            }
            GeometryReader { geometry in
                let used = max(0, disk.capacity - disk.free)
                let capacity = Double(max(1, disk.capacity))
                let marked = min(used, chosenBytes)
                HStack(spacing: 0) {
                    Rectangle().fill(Color(red: 0.30, green: 0.37, blue: 0.53))
                        .frame(width: geometry.size.width * Double(used - marked) / capacity)
                    Rectangle().fill(accent)
                        .frame(width: geometry.size.width * Double(marked) / capacity)
                    Spacer(minLength: 0)
                }
                .background(.primary.opacity(0.10))
                .clipShape(Capsule())
            }
            .frame(height: 9)
            .accessibilityHidden(true)
            if let lastScan {
                HStack(spacing: 4) {
                    Text("Последний замер")
                    Text(lastScan, style: .time).monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(muted)
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 24)
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").foregroundStyle(muted).accessibilityHidden(true)
            TextField("Найти кэш или папку", text: $search)
                .textFieldStyle(.plain)
                .focused($searchFocused)
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Очистить поиск")
            }
            Toggle("Только доступные", isOn: $onlyAvailable)
                .toggleStyle(.checkbox)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 10)
        .background(panel)
        .background {
            Button("Поиск") { searchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .hidden()
        }
    }

    private var selectionBar: some View {
        HStack {
            Text("Папки для очистки").font(.headline)
            Spacer()
            Button(visibleAvailable.count == available.count ? "Выбрать всё доступное" : "Выбрать найденные") {
                selected.formUnion(visibleAvailable.map(\.id))
            }
            .disabled(working || visibleAvailable.allSatisfy { selected.contains($0.id) })
            Button("Снять выбор") { selected.removeAll() }
                .disabled(working || selected.isEmpty)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 10)
        .background(.primary.opacity(0.035))
    }

    private func row(_ entry: Entry) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                Toggle(isOn: Binding(get: { selected.contains(entry.id) }, set: { checked in
                    if checked { selected.insert(entry.id) } else { selected.remove(entry.id) }
                })) { Text(entry.target.name) }
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(working || !entry.available)
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.target.name).fontWeight(.semibold)
                    Text(entry.target.detail).foregroundStyle(muted)
                    if let issue = entry.problem {
                        Text(issue).foregroundStyle(warning)
                    }
                }
                .font(.callout)
                .help("~/" + entry.target.path)
                Spacer(minLength: 12)
                Text(entry.bytes > 0 ? Cleaner.format(entry.bytes) : "—")
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(entry.available ? accent : muted)
            }
            .padding(.vertical, 11)
            .contextMenu {
                Button("Скопировать путь") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(cleaner.home.appendingPathComponent(entry.target.path).path, forType: .string)
                }
            }
            Divider()
        }
    }

    private func report(_ result: CleanupResult) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Очищено папок: \(result.removed)").fontWeight(.semibold)
            if let delta = result.freeChange {
                Text(delta >= 0 ? "Свободного места прибавилось \(Cleaner.format(delta))" :
                     "За время очистки свободное место уменьшилось на \(Cleaner.format(-delta))")
                    .foregroundStyle(muted)
            }
            if !result.skipped.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(result.skipped.enumerated()), id: \.offset) { item in
                            Text(item.element).foregroundStyle(warning)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: min(100, CGFloat(result.skipped.count) * 26))
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 26)
        .padding(.vertical, 10)
    }

    private var footer: some View {
        HStack {
            if working {
                ProgressView().controlSize(.small)
                Text(cleaning ? "Очистка и повторный замер…" : "Измеряю папки…")
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Выбрано: \(chosen.count) · около \(Cleaner.format(chosenBytes))")
                        .monospacedDigit()
                    if hiddenSelection > 0 {
                        Text("Скрыто фильтром: \(hiddenSelection)")
                            .font(.caption)
                            .foregroundStyle(muted)
                    }
                }
            }
            Spacer()
            Button("Очистить выбранное") {
                pending = chosen
                confirm = true
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(working || chosen.isEmpty ? Color.primary : (dark ? Color.black : Color.white))
            .disabled(working || chosen.isEmpty)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 14)
        .background(panel)
    }

    @MainActor private func refresh() {
        working = true
        Task {
            let measured = await Task.detached(priority: .utility) { [cleaner] in (cleaner.scan(), cleaner.disk()) }.value
            entries = measured.0
            disk = measured.1
            selected.formIntersection(Set(available.map(\.id)))
            lastScan = Date()
            working = false
        }
    }

    @MainActor private func performCleanup() {
        working = true
        cleaning = true
        let snapshot = pending
        selected.removeAll()
        Task {
            let measured = await Task.detached(priority: .utility) { [cleaner] in
                let outcome = cleaner.clean(snapshot)
                return (outcome, cleaner.scan(), cleaner.disk())
            }.value
            result = measured.0
            entries = measured.1
            disk = measured.2
            cleaning = false
            lastScan = Date()
            working = false
        }
    }
}
