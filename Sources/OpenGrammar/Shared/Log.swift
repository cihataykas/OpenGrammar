import os

/// Never log what the user writes: only counts, states and errors.
nonisolated enum Log {
    static let app = Logger(subsystem: "com.cihataykas.opengrammar", category: "app")
    static let engine = Logger(subsystem: "com.cihataykas.opengrammar", category: "engine")
    static let text = Logger(subsystem: "com.cihataykas.opengrammar", category: "text")
    static let live = Logger(subsystem: "com.cihataykas.opengrammar", category: "live")
    static let lookup = Logger(subsystem: "com.cihataykas.opengrammar", category: "lookup")
}
