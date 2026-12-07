//
//  SequenceHistory.swift
//  AutoClicker
//
//  多点序列的历史记录
//

import Foundation

/// 历史记录里的一条：某个时刻的整套步骤
struct SequenceHistoryEntry: Codable, Equatable, Identifiable {
    var id = UUID()
    var date: Date
    var steps: [SequenceStep]
}

/// 用过的序列，最新的在前。纯逻辑，不涉及读写。
///
/// 记录是自动的：序列开始运行时记一次，被清空或被历史记录替换之前也记一次，
/// 所以录好的流程不会因为误点"清空"或重新录制而丢失。
struct SequenceHistory: Codable, Equatable {
    static let capacity = 20

    private(set) var entries: [SequenceHistoryEntry] = []

    /// 记下一套步骤。和已有的某条完全相同时不重复记录，只是把那条提到最前并更新时间。
    mutating func record(_ steps: [SequenceStep], at date: Date = Date()) {
        guard !steps.isEmpty else { return }

        entries.removeAll { $0.steps == steps }
        entries.insert(SequenceHistoryEntry(date: date, steps: steps), at: 0)

        if entries.count > Self.capacity {
            entries.removeLast(entries.count - Self.capacity)
        }
    }

    mutating func remove(id: SequenceHistoryEntry.ID) {
        entries.removeAll { $0.id == id }
    }

    mutating func removeAll() {
        entries.removeAll()
    }
}

/// 把历史记录存成一个 JSON 文件。
/// 不放进 UserDefaults：拖拽步骤带着完整轨迹，二十条历史可能有几 MB。
/// 也不放进 `ClickSettings`：这样设置的结构变了、被重置为默认时，历史记录不受影响。
struct SequenceHistoryStore {
    let fileURL: URL

    /// ~/Library/Application Support/AutoClicker/sequence_history.json
    static var standard: SequenceHistoryStore? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return SequenceHistoryStore(
            fileURL: support.appendingPathComponent("AutoClicker/sequence_history.json")
        )
    }

    func load() -> SequenceHistory {
        guard let data = try? Data(contentsOf: fileURL),
              let history = try? JSONDecoder().decode(SequenceHistory.self, from: data) else {
            return SequenceHistory()
        }
        return history
    }

    func save(_ history: SequenceHistory) {
        guard let data = try? JSONEncoder().encode(history) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: fileURL, options: .atomic)
    }
}
