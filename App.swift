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

    var body: some Scene { WindowGroup { Dashboard() } }
}

private struct MainScene: App {
    var body: some Scene {
        Window("Место на диске", id: "disk") { Dashboard() }
            .defaultSize(width: 850, height: 770)
            .windowResizability(.contentMinSize)
    }
}

struct Dashboard: View {
    @State private var disk = Disk()
    @State private var entries = [Entry]()
    @State private var selected = Set<String>()
    @State private var pending = [Entry]()
    @State private var working = false
    @State private var cleaning = false
    @State private var confirm = false
    @State private var result: CleanupResult?

    let cleaner = Cleaner()
    let accent = Color(red: 0.72, green: 0.81, blue: 0.98)
    let muted = Color(red: 0.66, green: 0.69, blue: 0.77)
    let warning = Color(red: 1, green: 0.80, blue: 0.53)
    var available: [Entry] { entries.filter(\.available) }
    var chosen: [Entry] { available.filter { selected.contains($0.id) } }
    var chosenBytes: Int64 { chosen.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        VStack(spacing: 0) {
            header
            selectionBar
            if entries.isEmpty && working {
                Spacer()
                ProgressView("Измеряю папки…")
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(entries) { entry in row(entry) }
                    }
                    .padding(.horizontal, 26)
                }
            }
            if let result { report(result) }
            footer
        }
        .frame(minWidth: 680, minHeight: 540)
        .background(Color(red: 0.082, green: 0.094, blue: 0.133))
        .preferredColorScheme(.dark)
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
                Label("Место на диске", systemImage: "internaldrive")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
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
                .background(.white.opacity(0.10))
                .clipShape(Capsule())
            }
            .frame(height: 9)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 24)
    }

    private var selectionBar: some View {
        HStack {
            Text("Папки для очистки").font(.headline)
            Spacer()
            Button("Выбрать всё доступное") { selected = Set(available.map(\.id)) }
                .disabled(working || available.isEmpty || selected.count == available.count)
            Button("Снять выбор") { selected.removeAll() }
                .disabled(working || selected.isEmpty)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 10)
        .background(.white.opacity(0.045))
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
                Text("Выбрано: \(chosen.count) · около \(Cleaner.format(chosenBytes))")
                    .monospacedDigit()
            }
            Spacer()
            Button("Очистить выбранное") {
                pending = chosen
                confirm = true
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(working || chosen.isEmpty ? Color.primary : Color.black)
            .disabled(working || chosen.isEmpty)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 14)
        .background(Color(red: 0.125, green: 0.145, blue: 0.192))
    }

    @MainActor private func refresh() {
        working = true
        Task {
            let measured = await Task.detached(priority: .utility) { [cleaner] in (cleaner.scan(), cleaner.disk()) }.value
            entries = measured.0
            disk = measured.1
            selected.formIntersection(Set(available.map(\.id)))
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
            working = false
        }
    }
}
