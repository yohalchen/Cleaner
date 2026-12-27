import Foundation

public final class HistoryStore {
    public static let shared = HistoryStore()
    private let fileURL: URL
    private let queue = DispatchQueue(label: "cn.yohal.Cleaner.history")

    public init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("YohalCleaner")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("history.json")
    }

    public func load() -> [HistoryRecord] {
        queue.sync {
            guard let data = try? Data(contentsOf: fileURL),
                  let records = try? JSONDecoder().decode([HistoryRecord].self, from: data) else { return [] }
            return records.sorted { $0.date > $1.date }
        }
    }

    public func append(_ record: HistoryRecord) {
        queue.sync {
            var records: [HistoryRecord] = []
            if let data = try? Data(contentsOf: fileURL),
               let existing = try? JSONDecoder().decode([HistoryRecord].self, from: data) {
                records = existing
            }
            records.append(record)
            if records.count > 500 { records = Array(records.suffix(500)) }
            if let data = try? JSONEncoder().encode(records) {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }

    public func clear() {
        queue.sync { try? FileManager.default.removeItem(at: fileURL) }
    }
}
