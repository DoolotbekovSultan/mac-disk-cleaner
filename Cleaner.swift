import Foundation
import Darwin

struct Candidate: Sendable, Identifiable {
    let name: String
    let path: String
    let detail: String
    let processMarkers: [String]
    var projectRoot: String? = nil
    var id: String { path }

    static let all: [Self] = [
        .init(name: "Gradle", path: ".gradle/caches", detail: "Зависимости и промежуточные файлы сборок", processMarkers: ["org.gradle", "gradlewrappermain", "android studio.app"]),
        .init(name: "Gradle · временные файлы", path: ".gradle/.tmp", detail: "Временные файлы загрузок и сборок", processMarkers: ["org.gradle", "gradlewrappermain", "android studio.app"]),
        .init(name: "Go", path: "Library/Caches/go-build", detail: "Кэш компиляции Go", processMarkers: ["/bin/go ", "/pkg/tool/", "/bin/go\n"]),
        .init(name: "Xcode", path: "Library/Developer/Xcode/DerivedData", detail: "Промежуточные файлы компиляции и индексации", processMarkers: ["xcode.app/", "xcodebuild", "xcbuildservice", "swift-frontend"]),
        .init(name: "Chrome", path: "Library/Caches/Google/Chrome", detail: "Кэш браузера. Закройте Chrome для очистки", processMarkers: ["google chrome.app/"]),
        .init(name: "Dart", path: ".dartServer/.analysis-driver", detail: "Кэш анализатора Dart", processMarkers: ["analysis_server", "dart language-server"]),
        .init(name: "Shorebird", path: ".shorebird/bin/cache", detail: "Скачанные компоненты Shorebird", processMarkers: ["shorebird"]),
        .init(name: "Homebrew", path: "Library/Caches/Homebrew", detail: "Скачанные пакеты и служебный кэш", processMarkers: ["/brew ", "/brew.rb"]),
        .init(name: "Spotify", path: "Library/Caches/com.spotify.client", detail: "Кэш приложения. Закройте Spotify для очистки", processMarkers: ["spotify.app/"]),
        .init(name: "npm", path: ".npm/_cacache", detail: "Кэш скачанных пакетов npm", processMarkers: ["npm ", "npm install", "npm ci"]),
        .init(name: "pip", path: "Library/Caches/pip", detail: "Кэш скачанных пакетов Python", processMarkers: ["pip install", "-m pip"]),
        .init(name: "CocoaPods", path: "Library/Caches/CocoaPods", detail: "Кэш зависимостей iOS", processMarkers: ["pod install", "pod update", "xcodebuild"]),
        .init(name: "Dart / Flutter · пакеты", path: ".pub-cache/hosted", detail: "Скачанные пакеты pub.dev", processMarkers: ["flutter_tools.snapshot", "dart pub", "dartdev", "analysis_server"]),
        .init(name: "Gradle · журналы", path: ".gradle/daemon", detail: "Журналы и реестр фоновых процессов Gradle", processMarkers: ["org.gradle", "gradlewrappermain", "android studio.app"])
    ]
}

struct Entry: Identifiable, Sendable {
    let target: Candidate
    let bytes: Int64
    var problem: String? = nil
    var id: String { target.id }
    var available: Bool { bytes > 0 && problem == nil }
}

struct Disk: Sendable {
    var free: Int64 = 0
    var capacity: Int64 = 0
}

struct CleanupResult: Sendable {
    let freeChange: Int64?
    let removed: Int
    let skipped: [String]
}

struct Cleaner: Sendable {
    let home: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home.resolvingSymlinksInPath()
    }

    private func projectTargets() -> [Candidate] {
        let root = "develop/projects"
        let fm = FileManager.default
        let ignore = Set(["build", "node_modules", "Pods", "vendor", "ios", "macos", "android", "third_party", "assets"])
        let blockers = ["flutter_tools.snapshot", "analysis_server", "dart language-server",
                        "org.gradle", "android studio.app", "xcodebuild", "xcbuildservice", "swift-frontend"]
        var found = [Candidate]()
        func visit(_ relative: String, depth: Int) {
            let url = home.appendingPathComponent(relative)
            guard inspectPath(url).exists else { return }
            if fm.fileExists(atPath: url.appendingPathComponent("pubspec.yaml").path) {
                let name = url.lastPathComponent
                for (suffix, label) in [
                    (".dart_tool", "Dart"), ("android/.gradle", "Gradle проекта"),
                    ("build/app/intermediates", "Промежуточные Android-файлы"),
                    ("build/app/tmp", "Временные Android-файлы")
                ] {
                    let path = relative + "/" + suffix
                    if fm.fileExists(atPath: home.appendingPathComponent(path).path) {
                        found.append(Candidate(name: name + " · " + label, path: path,
                            detail: String(relative.dropFirst(root.count + 1)),
                            processMarkers: blockers, projectRoot: relative))
                    }
                }
            }
            guard depth < 5, let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles) else { return }
            for child in children where !ignore.contains(child.lastPathComponent) {
                let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                if values?.isDirectory == true && values?.isSymbolicLink == false {
                    visit(relative + "/" + child.lastPathComponent, depth: depth + 1)
                }
            }
        }
        visit(root, depth: 0)
        return found
    }

    private func checkProject(_ url: URL, relativeRoot: String) -> String? {
        let fm = FileManager.default
        let project = home.appendingPathComponent(relativeRoot)
        var current = project
        var enclosingRepositories = [URL]()
        while current.path.hasPrefix(home.path + "/") {
            if fm.fileExists(atPath: current.appendingPathComponent(".git").path) {
                enclosingRepositories.append(current)
            }
            current.deleteLastPathComponent()
        }
        guard !enclosingRepositories.isEmpty else { return "Репозиторий Git не найден" }
        for (index, repository) in enclosingRepositories.enumerated() {
            let path = String(url.path.dropFirst(repository.path.count + 1))
            let tracked = run("/usr/bin/git", ["-C", repository.path, "--literal-pathspecs", "ls-files", "-z", "--", path])
            if tracked.status != 0 || !tracked.output.isEmpty { return "Папка содержит файлы, отслеживаемые Git, или проверка Git не удалась" }
            if index == 0 {
                let ignored = run("/usr/bin/git", ["-C", repository.path, "check-ignore", "--", path + "/"])
                if ignored.status != 0 { return "Git не подтвердил, что папка исключена из репозитория" }
            }
        }
        return nil
    }

    private func protectProjectContents(_ url: URL) throws {
        let fm = FileManager.default
        let protected = Set(["apk", "aab", "ipa", "xcarchive", "app", "keystore", "jks", "p12", "mobileprovision",
                             "dart", "kt", "kts", "java", "swift", "ts", "tsx", "jsx", "go", "py", "c", "cpp", "h", "rs"])
        var readError: Error?
        guard let files = fm.enumerator(at: url, includingPropertiesForKeys: nil, errorHandler: { _, error in
            readError = error
            return false
        }) else { throw CocoaError(.fileReadUnknown) }
        for case let item as URL in files {
            let name = item.lastPathComponent.lowercased()
            if name == ".git" || name == ".env" || name.hasPrefix(".env.") || protected.contains(item.pathExtension.lowercased()) {
                throw CocoaError(.fileWriteNoPermission, userInfo: [NSLocalizedDescriptionKey: "Найден исходный файл, готовая сборка, ключ или конфигурация. Папка сохранена"])
            }
        }
        if let readError { throw readError }
    }

    static func format(_ bytes: Int64) -> String {
        let units = ["Б", "КБ", "МБ", "ГБ", "ТБ"]
        var value = Double(bytes)
        var unit = 0
        while abs(value) >= 1000 && unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        let number = TextNumber.format(value, digits: unit == 0 ? 0 : 1)
        return "\(number) \(units[unit])"
    }

    func disk() -> Disk {
        var info = statfs()
        guard statfs(home.path, &info) == 0 else { return Disk() }
        return Disk(free: Int64(info.f_bavail) * Int64(info.f_bsize),
                    capacity: Int64(info.f_blocks) * Int64(info.f_bsize))
    }

    private func run(_ executable: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        } catch {
            return (-1, "")
        }
    }

    private func processes() -> String? {
        let result = run("/bin/ps", ["-axww", "-o", "command="])
        return result.status == 0 ? result.output.lowercased() : nil
    }

    private func inspectPath(_ url: URL) -> (exists: Bool, issue: String?) {
        var info = stat()
        if lstat(url.path, &info) != 0 {
            if errno == ENOENT { return (false, nil) }
            return (false, "Нет доступа к папке")
        }
        guard (info.st_mode & S_IFMT) == S_IFDIR,
              url.resolvingSymlinksInPath().path == url.path else {
            return (false, "Путь ведёт к ссылке или другому типу файла")
        }
        // Avoid recursing into a mounted volume, including mounts inside a cache.
        var mount = statfs()
        guard statfs(url.path, &mount) == 0 else { return (false, "Не удалось проверить том") }
        let device = withUnsafeBytes(of: &mount.f_mntonname) {
            String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        if device == url.path { return (false, "Папка является отдельным томом") }
        return (true, nil)
    }

    private func eligibility(_ target: Candidate, _ url: URL, _ processes: String?) -> String? {
        guard let processes else { return "Не удалось проверить запущенные приложения" }
        if target.processMarkers.contains(where: { processes.contains($0) }) {
            return "Возможно используется. Закройте приложение или завершите сборку"
        }
        if let root = target.projectRoot {
            if let issue = checkProject(url, relativeRoot: root) { return issue }
            do {
                try checkForMounts(url)
                try protectProjectContents(url)
            } catch {
                return error.localizedDescription
            }
        }
        return nil
    }

    func scan() -> [Entry] {
        let currentProcesses = processes()
        return (Candidate.all + projectTargets()).map { target in
            let url = home.appendingPathComponent(target.path)
            let status = inspectPath(url)
            guard status.exists else { return Entry(target: target, bytes: 0, problem: status.issue) }
            let size = run("/usr/bin/du", ["-skx", url.path])
            let bytes = (Int64(size.output.split(whereSeparator: \.isWhitespace).first ?? "") ?? 0) * 1024
            return Entry(target: target, bytes: bytes,
                         problem: size.status == 0 ? eligibility(target, url, currentProcesses) : "Размер неполный: нет доступа к части файлов")
        }.sorted { $0.bytes == $1.bytes ? $0.target.name < $1.target.name : $0.bytes > $1.bytes }
    }

    func clean(_ entries: [Entry]) -> CleanupResult {
        let before = disk()
        var removed = 0
        var skipped = [String]()
        for entry in entries where entry.available {
            let target = entry.target
            let url = home.appendingPathComponent(target.path)
            guard Candidate.all.contains(where: { $0.id == target.id }) ||
                  (target.projectRoot?.hasPrefix("develop/projects/") == true &&
                   ["/.dart_tool", "/android/.gradle", "/build/app/intermediates", "/build/app/tmp"].contains(where: {
                       target.path == (target.projectRoot ?? "") + $0
                   })) else { continue }
            let status = inspectPath(url)
            guard status.exists else {
                skipped.append("\(target.name) — \(status.issue ?? "папка уже отсутствует")")
                continue
            }
            if let issue = eligibility(target, url, processes()) {
                skipped.append("\(target.name) — \(issue)")
                continue
            }
            do {
                // A physical walk does not follow symlinks. XDEV limits disk usage
                // scans, but removal requires an explicit check for nested mounts.
                try checkForMounts(url)
                guard inspectPath(url).exists else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                try FileManager.default.removeItem(at: url)
                removed += 1
            } catch {
                skipped.append("\(target.name) — \(error.localizedDescription)")
            }
        }
        let after = disk()
        let change = before.capacity > 0 && after.capacity == before.capacity ? after.free - before.free : nil
        return CleanupResult(freeChange: change, removed: removed, skipped: skipped)
    }

    private func checkForMounts(_ url: URL) throws {
        var mounts: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&mounts, MNT_NOWAIT)
        guard count > 0, let mounts else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSLocalizedDescriptionKey: "Не удалось проверить подключённые тома"])
        }
        for index in 0..<Int(count) {
            var name = mounts[index].f_mntonname
            let path = withUnsafeBytes(of: &name) {
                String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
            }
            let canonical = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            if canonical == url.path || canonical.hasPrefix(url.path + "/") {
                throw CocoaError(.fileWriteNoPermission, userInfo: [NSLocalizedDescriptionKey: "Внутри папки подключён отдельный том"])
            }
        }
    }
}

private enum TextNumber {
    static func format(_ number: Double, digits: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.maximumFractionDigits = digits
        return formatter.string(from: NSNumber(value: number)) ?? "\(number)"
    }
}
