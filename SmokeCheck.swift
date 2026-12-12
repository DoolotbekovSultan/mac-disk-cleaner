import Foundation

@main
struct SmokeCheck {
    static func main() throws {
        let fm = FileManager.default
        let home = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let project = home.appendingPathComponent("develop/projects/sample")
        func file(_ name: String, _ content: String) throws {
            let url = home.appendingPathComponent(name)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }
        func git(_ args: [String]) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", project.path] + args
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            precondition(process.terminationStatus == 0)
        }
        let base = "develop/projects/sample/"
        try file(base + "pubspec.yaml", "name: sample")
        try file(base + ".gitignore", ".dart_tool/\nandroid/.gradle/\nbuild/\n")
        try file(base + ".dart_tool/source.dart", "void main() {}")
        try file(base + "android/.gradle/tracked.bin", "tracked")
        try file(base + "build/app/intermediates/keep.apk", "release")
        try file(base + "build/app/tmp/temporary.bin", "temporary")
        try file(base + "lib/main.dart", "void main() {}")
        try file("Library/Caches/go-build/cache", "go cache")
        try fm.createDirectory(at: home.appendingPathComponent(".gradle"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: home.appendingPathComponent(".gradle/caches"),
                                  withDestinationURL: project.appendingPathComponent("lib"))
        try git(["init", "-q"])
        try git(["add", "-f", "android/.gradle/tracked.bin"])
        let cleaner = Cleaner(home: home)
        let entries = cleaner.scan()
        for path in [base + ".dart_tool", base + "android/.gradle", base + "build/app/intermediates", ".gradle/caches"] {
            precondition(entries.first { $0.id == path }?.problem != nil, path)
        }
        let temporary = entries.first { $0.id == base + "build/app/tmp" }
        precondition(temporary?.available == true, temporary?.problem ?? "Temporary cache missing")
        let outcome = cleaner.clean([temporary!])
        precondition(outcome.removed == 1 && outcome.skipped.isEmpty)
        precondition(!fm.fileExists(atPath: project.appendingPathComponent("build/app/tmp").path))
        for path in [base + ".dart_tool/source.dart", base + "android/.gradle/tracked.bin", base + "build/app/intermediates/keep.apk", base + "lib/main.dart", "Library/Caches/go-build/cache"] {
            precondition(fm.fileExists(atPath: home.appendingPathComponent(path).path), path)
        }
        print("Очистка временной папки и защита файлов проверены.")
    }
}
