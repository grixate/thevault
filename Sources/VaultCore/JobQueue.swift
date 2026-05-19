import Foundation

public actor BackgroundJobQueue {
    public enum Kind: String, Sendable {
        case indexBlocks
        case embedBlocks
        case extractObjects
    }

    public struct Job: Identifiable, Sendable {
        public var id: String
        public var kind: Kind
        public var ownerID: String
        public var createdAt: Date

        public init(id: String = VaultID.make("job"), kind: Kind, ownerID: String, createdAt: Date = Date()) {
            self.id = id
            self.kind = kind
            self.ownerID = ownerID
            self.createdAt = createdAt
        }
    }

    private var jobs: [Job] = []

    public init() {}

    public func enqueue(_ job: Job) {
        if jobs.contains(where: { $0.kind == job.kind && $0.ownerID == job.ownerID }) {
            return
        }
        jobs.append(job)
    }

    public func next() -> Job? {
        guard !jobs.isEmpty else { return nil }
        return jobs.removeFirst()
    }

    public func pending() -> [Job] {
        jobs
    }
}
