import Foundation

public struct HelperProcessStatus: Codable, Equatable, Sendable {
    public var running: Bool
    public var baseURL: URL?
    public var message: String

    public init(running: Bool, baseURL: URL?, message: String) {
        self.running = running
        self.baseURL = baseURL
        self.message = message
    }
}

public actor HelperProcessController {
    private var process: Process?
    private var token = UUID().uuidString
    private var port: Int
    private var executableURL: URL?

    public init(executableURL: URL? = nil, port: Int = Int.random(in: 48_000...59_000)) {
        self.executableURL = executableURL
        self.port = port
    }

    public var client: LocalHelperClient {
        LocalHelperClient(baseURL: baseURL, token: token)
    }

    public func makeClient() -> LocalHelperClient {
        client
    }

    public var baseURL: URL {
        URL(string: "http://127.0.0.1:\(port)")!
    }

    public func status() async -> HelperProcessStatus {
        if process?.isRunning == true {
            do {
                let health = try await client.health()
                return HelperProcessStatus(running: true, baseURL: baseURL, message: "\(health.status) \(health.version)")
            } catch {
                return HelperProcessStatus(running: true, baseURL: baseURL, message: "Running, health check failed: \(error.localizedDescription)")
            }
        }
        return HelperProcessStatus(running: false, baseURL: nil, message: "Not running")
    }

    @discardableResult
    public func start() async -> HelperProcessStatus {
        if process?.isRunning == true {
            return await status()
        }
        guard let executable = executableURL ?? Self.findBundledExecutable() ?? Self.findSiblingBuildExecutable() else {
            return HelperProcessStatus(running: false, baseURL: nil, message: "VaultAIEngine executable not found")
        }
        token = UUID().uuidString
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--serve", "--token", token, "--port", "\(port)"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            self.process = process
            for _ in 0..<20 {
                do {
                    let health = try await client.health()
                    return HelperProcessStatus(running: true, baseURL: baseURL, message: "\(health.status) \(health.version)")
                } catch {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
            }
            return HelperProcessStatus(running: process.isRunning, baseURL: baseURL, message: "Started, waiting for health")
        } catch {
            return HelperProcessStatus(running: false, baseURL: nil, message: error.localizedDescription)
        }
    }

    public func stop() {
        process?.terminate()
        process = nil
    }

    private static func findBundledExecutable() -> URL? {
        let bundle = Bundle.main
        let candidates = [
            bundle.url(forResource: "VaultAIEngine", withExtension: nil),
            bundle.privateFrameworksURL?.appendingPathComponent("VaultAIEngine"),
            bundle.bundleURL.appendingPathComponent("Contents/MacOS/VaultAIEngine")
        ]
        return candidates.compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private static func findSiblingBuildExecutable() -> URL? {
        let executable = Bundle.main.executableURL
        let directory = executable?.deletingLastPathComponent()
        let candidates = [
            directory?.appendingPathComponent("VaultAIEngine"),
            directory?
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("VaultAIEngine")
        ]
        return candidates.compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}
