import Foundation
import AppKit
import CryptoKit

/// 统计时间维度
public enum TimeScope: String, CaseIterable, Identifiable {
    case day = "日"
    case week = "周"
    case month = "月"
    case year = "年"
    
    public var id: String { rawValue }
    
    public var title: String {
        switch self {
        case .day: return "今日"
        case .week: return "本周"
        case .month: return "本月"
        case .year: return "本年"
        }
    }
}

/// 单个应用的使用记录
public struct AppUsageRecord: Identifiable, Codable, Equatable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public var appName: String
    public var durationSeconds: TimeInterval
    /// 激活/切换至前台的次数
    public var activationCount: Int
    public var lastActiveDate: Date
    
    public init(
        bundleIdentifier: String,
        appName: String,
        durationSeconds: TimeInterval = 0,
        activationCount: Int = 1,
        lastActiveDate: Date = Date()
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.durationSeconds = durationSeconds
        self.activationCount = activationCount
        self.lastActiveDate = lastActiveDate
    }
    
    /// 人类易读的时长文本（如 "1小时25分" 或 "4分钟"）
    public var formattedDuration: String {
        let total = Int(durationSeconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        
        if hours > 0 {
            return "\(hours)小时\(minutes)分"
        } else if minutes > 0 {
            return "\(minutes)分钟"
        } else {
            return "\(max(1, seconds))秒"
        }
    }
}

/// 定时事件/自动化任务的触发统计
public struct EventTriggerRecord: Identifiable, Codable, Equatable {
    public var id: UUID
    public var taskName: String
    public var triggerTypeTitle: String
    public var count: Int
    public var ignoredCount: Int?
    public var lastTriggeredAt: Date
    
    public var effectiveIgnoredCount: Int { ignoredCount ?? 0 }
    public var effectiveDoneCount: Int { max(0, count - effectiveIgnoredCount) }
    
    public static func normalizedKey(for taskName: String, fallbackId: UUID? = nil) -> String {
        let trimmed = taskName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (fallbackId?.uuidString ?? "") : trimmed
    }

    /// 为同一任务下的单个清单子项生成确定性 UUID，保证当日多次触发可稳定累加到同一条统计记录
    public static func checklistItemKey(taskId: UUID, itemText: String) -> UUID {
        let normalized = itemText.trimmingCharacters(in: .whitespacesAndNewlines)
        let digest = Array(SHA256.hash(data: Data("\(taskId.uuidString)::\(normalized)".utf8)))
        var bytes = Array(digest.prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let tuple: uuid_t = (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        )
        return UUID(uuid: tuple)
    }
    
    /// 将同一事件名称（不同 UUID）的触发记录合并并按总次数倒序排列
    public static func mergeByTaskName<S: Sequence>(_ events: S) -> [EventTriggerRecord] where S.Element == EventTriggerRecord {
        var merged: [String: EventTriggerRecord] = [:]
        for ev in events {
            let key = normalizedKey(for: ev.taskName, fallbackId: ev.id)
            if var exist = merged[key] {
                exist.count += ev.count
                let mergedIgnored = exist.effectiveIgnoredCount + ev.effectiveIgnoredCount
                exist.ignoredCount = mergedIgnored > 0 ? mergedIgnored : nil
                if ev.lastTriggeredAt >= exist.lastTriggeredAt {
                    exist.lastTriggeredAt = ev.lastTriggeredAt
                    exist.id = ev.id
                    exist.triggerTypeTitle = ev.triggerTypeTitle
                }
                merged[key] = exist
            } else {
                merged[key] = ev
            }
        }
        return merged.values.sorted {
            if $0.count != $1.count {
                return $0.count > $1.count
            }
            if $0.lastTriggeredAt != $1.lastTriggeredAt {
                return $0.lastTriggeredAt > $1.lastTriggeredAt
            }
            return $0.id.uuidString < $1.id.uuidString
        }
    }
    
    public init(
        id: UUID,
        taskName: String,
        triggerTypeTitle: String,
        count: Int = 1,
        ignoredCount: Int? = nil,
        lastTriggeredAt: Date = Date()
    ) {
        self.id = id
        self.taskName = taskName
        self.triggerTypeTitle = triggerTypeTitle
        self.count = count
        self.ignoredCount = ignoredCount
        self.lastTriggeredAt = lastTriggeredAt
    }
}

/// 单次历史事件触发日志（用于在时间带展现已发生事件）
public struct PastEventLogItem: Identifiable, Codable, Equatable {
    public var id: UUID
    public var taskId: UUID?
    public var taskName: String
    public var triggerTypeTitle: String
    public var timestamp: Date
    public var kindString: String // countdown, daily, interval, once, calendar
    public var actionDesc: String
    public var isIgnored: Bool?
    public var checklistItemIds: [UUID]?
    
    public var effectiveIsIgnored: Bool { isIgnored ?? false }
    
    public init(
        id: UUID = UUID(),
        taskId: UUID? = nil,
        taskName: String,
        triggerTypeTitle: String,
        timestamp: Date = Date(),
        kindString: String = "once",
        actionDesc: String = "",
        isIgnored: Bool? = nil,
        checklistItemIds: [UUID]? = nil
    ) {
        self.id = id
        self.taskId = taskId
        self.taskName = taskName
        self.triggerTypeTitle = triggerTypeTitle
        self.timestamp = timestamp
        self.kindString = kindString
        self.actionDesc = actionDesc
        self.isIgnored = isIgnored
        self.checklistItemIds = checklistItemIds
    }
}

/// 某一日期的屏幕时间与事件统计完整记录
public struct DailyScreenTimeRecord: Codable, Equatable {
    public let dateString: String // 格式: yyyy-MM-dd
    public var totalActiveSeconds: TimeInterval
    public var totalIdleSeconds: TimeInterval
    public var appUsages: [String: AppUsageRecord] // Key 为 bundleIdentifier
    public var eventTriggers: [UUID: EventTriggerRecord] // Key 为 Task UUID
    public var pastEventLogs: [PastEventLogItem]? // 触发历史流水日志
    
    enum CodingKeys: String, CodingKey {
        case dateString, totalActiveSeconds, totalIdleSeconds, appUsages, eventTriggers, pastEventLogs
    }
    
    public init(
        dateString: String,
        totalActiveSeconds: TimeInterval = 0,
        totalIdleSeconds: TimeInterval = 0,
        appUsages: [String: AppUsageRecord] = [:],
        eventTriggers: [UUID: EventTriggerRecord] = [:],
        pastEventLogs: [PastEventLogItem] = []
    ) {
        self.dateString = dateString
        self.totalActiveSeconds = totalActiveSeconds
        self.totalIdleSeconds = totalIdleSeconds
        self.appUsages = appUsages
        self.eventTriggers = eventTriggers
        self.pastEventLogs = pastEventLogs
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dateString = try container.decode(String.self, forKey: .dateString)
        totalActiveSeconds = try container.decode(TimeInterval.self, forKey: .totalActiveSeconds)
        totalIdleSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .totalIdleSeconds) ?? 0
        appUsages = try container.decode([String: AppUsageRecord].self, forKey: .appUsages)
        eventTriggers = try container.decode([UUID: EventTriggerRecord].self, forKey: .eventTriggers)
        pastEventLogs = try container.decodeIfPresent([PastEventLogItem].self, forKey: .pastEventLogs)
    }
    
    /// 按使用时长倒序排列的应用记录列表（带稳定兜底排序）
    public var sortedApps: [AppUsageRecord] {
        appUsages.values.sorted {
            if $0.durationSeconds != $1.durationSeconds {
                return $0.durationSeconds > $1.durationSeconds
            }
            return $0.bundleIdentifier < $1.bundleIdentifier
        }
    }
    
    /// 按触发次数倒序排列的事件列表（同名事件自动合并，带稳定兜底排序）
    public var sortedEventTriggers: [EventTriggerRecord] {
        EventTriggerRecord.mergeByTaskName(eventTriggers.values)
    }
    
    /// 今日所有事件累计触发的总次数
    public var totalEventTriggerCount: Int {
        eventTriggers.values.reduce(0) { $0 + $1.count }
    }
    
    /// 人类易读的总时长
    public var formattedTotalDuration: String {
        let total = Int(totalActiveSeconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        
        if hours > 0 {
            return "\(hours)小时\(minutes)分"
        } else if minutes > 0 {
            return "\(minutes)分钟"
        } else {
            return "\(total)秒"
        }
    }
}

/// 柱状图单个时间桶（天或月）统计数据
public struct ScreenTimeBucket: Identifiable, Equatable {
    public let id: String
    public let label: String
    public let fullLabel: String
    public let durationSeconds: TimeInterval
    public let date: Date
    
    public init(
        id: String,
        label: String,
        fullLabel: String,
        durationSeconds: TimeInterval,
        date: Date
    ) {
        self.id = id
        self.label = label
        self.fullLabel = fullLabel
        self.durationSeconds = durationSeconds
        self.date = date
    }
    
    public var formattedDuration: String {
        let total = Int(durationSeconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else if minutes > 0 {
            return "\(minutes)m"
        } else if seconds > 0 {
            return "\(seconds)s"
        } else {
            return "0m"
        }
    }
}

/// 某个时间跨度（日/周/月/年）聚合统计结果
public struct AggregatedScreenTimeStats: Equatable {
    public var scope: TimeScope
    public var totalActiveSeconds: TimeInterval
    public var totalIdleSeconds: TimeInterval
    public var sortedApps: [AppUsageRecord]
    public var sortedEventTriggers: [EventTriggerRecord]
    public var totalEventTriggerCount: Int
    public var periodDescription: String
    public var dailyAverageSeconds: TimeInterval
    public var pastEventLogs: [PastEventLogItem]
    public var buckets: [ScreenTimeBucket]
    
    public init(
        scope: TimeScope,
        totalActiveSeconds: TimeInterval = 0,
        totalIdleSeconds: TimeInterval = 0,
        sortedApps: [AppUsageRecord] = [],
        sortedEventTriggers: [EventTriggerRecord] = [],
        totalEventTriggerCount: Int = 0,
        periodDescription: String = "",
        dailyAverageSeconds: TimeInterval = 0,
        pastEventLogs: [PastEventLogItem] = [],
        buckets: [ScreenTimeBucket] = []
    ) {
        self.scope = scope
        self.totalActiveSeconds = totalActiveSeconds
        self.totalIdleSeconds = totalIdleSeconds
        self.sortedApps = sortedApps
        self.sortedEventTriggers = sortedEventTriggers
        self.totalEventTriggerCount = totalEventTriggerCount
        self.periodDescription = periodDescription
        self.dailyAverageSeconds = dailyAverageSeconds
        self.pastEventLogs = pastEventLogs
        self.buckets = buckets
    }
    
    public var totalScreenOnSeconds: TimeInterval {
        totalActiveSeconds + totalIdleSeconds
    }
    
    public var formattedTotalDuration: String {
        Self.formatCompactDuration(totalActiveSeconds)
    }
    
    public var formattedTotalScreenOnDuration: String {
        Self.formatCompactDuration(totalScreenOnSeconds)
    }
    
    public var formattedTotalIdleDuration: String {
        Self.formatCompactDuration(totalIdleSeconds)
    }
    
    public var formattedDailyAverage: String {
        Self.formatCompactDuration(dailyAverageSeconds)
    }
    
    private static func formatCompactDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }
}

/// 日历热力图单个日期格子的数据
public struct HeatmapDayItem: Identifiable, Equatable {
    public let id: String // yyyy-MM-dd
    public let date: Date
    public let value: Double // 应用为使用秒数，事件为触发次数
    public let isFuture: Bool
    
    public init(id: String, date: Date, value: Double, isFuture: Bool = false) {
        self.id = id
        self.date = date
        self.value = value
        self.isFuture = isFuture
    }
}
