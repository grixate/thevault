import Foundation
import GRDB

public final class AttachmentStore: Sendable {
    private let database: VaultDatabase
    private let rootURL: URL

    public init(database: VaultDatabase, rootURL: URL) {
        self.database = database
        self.rootURL = rootURL
    }

    public static func live(database: VaultDatabase) throws -> AttachmentStore {
        let support = try VaultDatabase.applicationSupportURL()
        let root = support.appendingPathComponent("Attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return AttachmentStore(database: database, rootURL: root)
    }

    public func save(data: Data, filename: String, mimeType: String, noteID: String, blockID: String? = nil) async throws -> Attachment {
        let attachmentID = VaultID.make("att")
        let safeFilename = filename.replacingOccurrences(of: "/", with: "-")
        let relativePath = "\(noteID)/\(attachmentID)-\(safeFilename)"
        let destination = rootURL.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)

        let attachment = Attachment(
            id: attachmentID,
            noteID: noteID,
            blockID: blockID,
            filename: safeFilename,
            mimeType: mimeType,
            relativePath: relativePath,
            byteCount: data.count
        )
        try await database.writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO attachments (id, note_id, block_id, filename, mime_type, relative_path, byte_count, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    attachment.id,
                    attachment.noteID,
                    attachment.blockID,
                    attachment.filename,
                    attachment.mimeType,
                    attachment.relativePath,
                    attachment.byteCount,
                    VaultDate.string(attachment.createdAt)
                ]
            )
        }
        return attachment
    }

    public func attachments(noteID: String) async throws -> [Attachment] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM attachments WHERE note_id = ? ORDER BY created_at DESC", arguments: [noteID])
                .map(Self.attachment(from:))
        }
    }

    public func url(for attachment: Attachment) -> URL {
        rootURL.appendingPathComponent(attachment.relativePath)
    }

    public func delete(_ attachment: Attachment) async throws {
        try? FileManager.default.removeItem(at: url(for: attachment))
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM attachments WHERE id = ?", arguments: [attachment.id])
        }
    }

    static func attachment(from row: Row) -> Attachment {
        Attachment(
            id: row["id"],
            noteID: row["note_id"],
            blockID: row["block_id"],
            filename: row["filename"],
            mimeType: row["mime_type"],
            relativePath: row["relative_path"],
            byteCount: row["byte_count"],
            createdAt: VaultDate.date(row["created_at"])
        )
    }
}
