import Foundation
import OSLog

public enum VaultLog {
    public static let subsystem = "com.thevault.app"
    public static let launch = Logger(subsystem: "com.thevault.app", category: "launch")
    public static let editor = Logger(subsystem: "com.thevault.app", category: "editor")
    public static let database = Logger(subsystem: "com.thevault.app", category: "database")
    public static let search = Logger(subsystem: "com.thevault.app", category: "search")
    public static let indexing = Logger(subsystem: "com.thevault.app", category: "indexing")
    public static let helper = Logger(subsystem: "com.thevault.app", category: "helper")
    public static let providers = Logger(subsystem: "com.thevault.app", category: "providers")
    public static let editorPoints = OSLog(subsystem: "com.thevault.app", category: .pointsOfInterest)
}
