import Foundation

// Both production helpers inherit their parent's sandbox. Run them inside a
// disposable sandbox with no network or keychain access and no user library.
@main struct PackagedHelpers {
    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ reason: String) { description = reason }
    }

    static func run(_ name: String, _ arguments: [String], stdin: String = "") throws -> Data {
        let job = Process()
        job.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(name)")
        job.arguments = arguments
        job.currentDirectoryURL = FileManager.default.temporaryDirectory
        job.environment = ["HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(),
                           "PATH": "/usr/bin:/bin", "DOTNET_EnableDiagnostics": "0",
                           "DOTNET_CLI_TELEMETRY_OPTOUT": "1"]
        let input = Pipe(), output = Pipe()
        job.standardInput = input
        job.standardOutput = output
        try job.run()
        let watchdog = DispatchWorkItem { if job.isRunning { job.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: watchdog)
        defer { watchdog.cancel() }
        try input.fileHandleForWriting.write(contentsOf: Data(stdin.utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        job.waitUntilExit()
        guard job.terminationReason == .exit, job.terminationStatus == 0 else {
            throw Failure("\(name) failed with status \(job.terminationStatus)")
        }
        return data
    }

    static func main() {
        do {
            let versionData = try run("owe-steam-helper", ["--version"])
            let version = String(decoding: versionData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let reply = try run("owe-steam-helper", ["serve"],
                                stdin: #"{"id":1,"method":"ping","params":{}}"# + "\n")
            guard let object = try JSONSerialization.jsonObject(with: reply) as? [String: Any],
                  object["id"] as? Int == 1, let fields = object["result"] as? [String: Any],
                  !version.isEmpty, fields["version"] as? String == version else {
                throw Failure("Steam helper failed its offline handshake")
            }
            print("PASS Steam helper version and offline ping")
            _ = try run("SceneCompiler", ["--shader-compile-helper"])
            print("PASS Scene compiler startup and shutdown")
        } catch {
            FileHandle.standardError.write(Data("Helper test failed: \(error)\n".utf8))
            exit(1)
        }
    }
}
