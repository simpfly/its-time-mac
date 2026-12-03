import Foundation

public struct ChecklistItem: Identifiable, Codable, Equatable, Hashable {
    public var id: UUID
    public var text: String
    public var isCompleted: Bool
    
    public init(id: UUID = UUID(), text: String, isCompleted: Bool = false) {
        self.id = id
        self.text = text
        self.isCompleted = isCompleted
    }
}

public enum PopupContentMode: Codable, Equatable, Hashable {
    case customChecklist(items: [ChecklistItem])     // 待办/日常检查清单
    case todaySystemAgenda                          // 今日日历日程与提醒事项
    case textNotification(message: String)          // 文本提示弹窗
}

public enum TriggerType: Codable, Equatable, Hashable {
    case once(Date)
    case countdown(totalSeconds: Int)                  // 倒计时
    case daily(hour: Int, minute: Int)                 // 每日固定时刻
    case weekly(weekdays: [Int], hour: Int, minute: Int) // 每周固定星期N与时刻 (1=周日...7=周六)
    case interval(intervalSeconds: Int)                // 循环间隔
    
    public var displayTitle: String {
        switch self {
        case .once(let date):
            return date.formatted(date: .abbreviated, time: .shortened)
        case .countdown(let secs):
            let m = secs / 60
            let s = secs % 60
            return s == 0 ? "\(m) 分钟" : "\(m)分\(s)秒"
        case .daily(let hour, let minute):
            return String(format: "每天 %02d:%02d", hour, minute)
        case .weekly(let weekdays, let hour, let minute):
            return String(format: "%@ %02d:%02d", Self.formatWeekdays(weekdays), hour, minute)
        case .interval(let secs):
            if secs < 60 {
                return "每 \(secs) 秒"
            }
            let m = secs / 60
            let s = secs % 60
            if m >= 60 && m % 60 == 0 && s == 0 {
                return "每 \(m / 60) 小时"
            }
            if s == 0 {
                return "每 \(m) 分钟"
            }
            return "每 \(m)分\(s)秒"
        }
    }
    
    /// 周一到周日全选常量 (Calendar weekday: 2=周一...7=周六, 1=周日)
    public static let allWeekdays: [Int] = [2, 3, 4, 5, 6, 7, 1]

    /// 将 Calendar weekday (1=周日...7=周六) 规范化为按周一到周日排序且去重的数组
    public static func normalizedWeekdays(_ weekdays: [Int]) -> [Int] {
        let valid = Set(weekdays.filter { (1...7).contains($0) })
        return allWeekdays.filter { valid.contains($0) }
    }

    /// 根据是否重复与星期集合构造定时触发器（全选 7 天时映射为 .daily，部分星期映射为 .weekly，不重复映射为 .once）
    public static func timedTrigger(
        isRepeating: Bool,
        weekdays: [Int],
        hour: Int,
        minute: Int,
        fallbackOnceWeekdays: [Int]? = nil
    ) -> TriggerType {
        if isRepeating {
            let normalized = normalizedWeekdays(weekdays)
            let effective = normalized.isEmpty ? allWeekdays : normalized
            if effective == allWeekdays {
                return .daily(hour: hour, minute: minute)
            }
            return .weekly(weekdays: effective, hour: hour, minute: minute)
        }
        if let onceDays = fallbackOnceWeekdays, !onceDays.isEmpty {
            let target = nextOccurrence(weekdays: onceDays, hour: hour, minute: minute)
                ?? nextOccurrence(hour: hour, minute: minute)
            return .once(target)
        }
        return .once(nextOccurrence(hour: hour, minute: minute))
    }
    
    /// 获取星期几的中文简写（"一"..."日"）
    public static func shortWeekdayName(for weekday: Int) -> String {
        switch weekday {
        case 1: return "日"
        case 2: return "一"
        case 3: return "二"
        case 4: return "三"
        case 5: return "四"
        case 6: return "五"
        case 7: return "六"
        default: return ""
        }
    }
    
    /// 格式化星期列表为简洁中文描述，如 "每周一"、"每周一、三、五"、"每周工作日"、"每周末"
    public static func formatWeekdays(_ weekdays: [Int]) -> String {
        let sorted = normalizedWeekdays(weekdays)
        guard !sorted.isEmpty else { return "每周" }
        if sorted == [2, 3, 4, 5, 6, 7, 1] {
            return "每天"
        }
        if sorted == [2, 3, 4, 5, 6] {
            return "每周工作日"
        }
        if sorted == [7, 1] {
            return "每周末"
        }
        let names = sorted.map { shortWeekdayName(for: $0) }
        return "每周" + names.joined(separator: "、")
    }
    
    /// 根据指定时分计算最近一次未来触发时间（今天未到则定为今天，已过则顺延至明天）
    public static func nextOccurrence(hour: Int, minute: Int, from now: Date = Date(), calendar: Calendar = .current) -> Date {
        var comps = calendar.dateComponents([.year, .month, .day], from: now)
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        guard let todayTarget = calendar.date(from: comps) else {
            return now
        }
        if todayTarget > now {
            return todayTarget
        }
        return calendar.date(byAdding: .day, value: 1, to: todayTarget) ?? todayTarget
    }
    
    /// 根据指定星期集合与时分计算最近一次未来触发时间
    public static func nextOccurrence(weekdays: [Int], hour: Int, minute: Int, from now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let validSet = Set(weekdays.filter { (1...7).contains($0) })
        guard !validSet.isEmpty else { return nil }
        let startOfToday = calendar.startOfDay(for: now)
        for dayOffset in 0...7 {
            guard let candidateDay = calendar.date(byAdding: .day, value: dayOffset, to: startOfToday) else { continue }
            let weekday = calendar.component(.weekday, from: candidateDay)
            guard validSet.contains(weekday) else { continue }
            var comps = calendar.dateComponents([.year, .month, .day], from: candidateDay)
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            if let targetDate = calendar.date(from: comps), targetDate > now {
                return targetDate
            }
        }
        return nil
    }
}

public enum ActionType: Codable, Equatable, Hashable {
    case none                                           // 仅通知提醒
    case popupContent(mode: PopupContentMode)           // 清单 / 今日日程
    case playLocalAudio(
        filePath: String,
        displayName: String,
        loop: Bool,
        volume: Double,
        durationSeconds: Int?
    )
    case openURL(urlString: String)
    
    public var summary: String {
        switch self {
        case .none:
            return "声音通知"
        case .popupContent(let mode):
            switch mode {
            case .textNotification:
                return "文本提示"
            case .customChecklist(let items):
                return "清单 (\(items.count)项)"
            case .todaySystemAgenda:
                return "今日日程"
            }
        case .playLocalAudio(let path, let name, let loop, _, let duration):
            let filename = name.isEmpty ? (path as NSString).lastPathComponent : name
            var desc = filename
            if loop { desc += " (循环)" }
            if let d = duration { desc += " (\(d / 60)分钟)" }
            return desc
        case .openURL(let urlString):
            let clean = urlString.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
            return clean
        }
    }
}

public struct ScheduleTask: Identifiable, Codable, Equatable {
    public var id: UUID
    public var name: String
    public var trigger: TriggerType
    public var action: ActionType
    public var isEnabled: Bool
    public var isPaused: Bool
    public var createdAt: Date
    public var lastTriggeredAt: Date?
    /// 历史累计触发总次数
    public var triggerCount: Int? = 0
    /// 是否在提醒触发时语音播报
    public var isVoiceAnnouncementEnabled: Bool? = false
    /// 识别到的链接网页标题（仅 openURL 动作使用，可选向后兼容）
    public var urlTitle: String? = nil
    
    public var effectiveTriggerCount: Int {
        triggerCount ?? 0
    }
    
    public var effectiveVoiceAnnouncementEnabled: Bool {
        isVoiceAnnouncementEnabled ?? false
    }

    /// 动作摘要文本：对于 openURL 优先返回识别到的网页标题，否则回退到 ActionType.summary
    public var actionSummary: String {
        if case .openURL = action, let title = urlTitle, !title.isEmpty {
            return title
        }
        return action.summary
    }
    
    public var countdownRemainingSeconds: Int?
    
    public init(
        id: UUID = UUID(),
        name: String,
        trigger: TriggerType,
        action: ActionType = .none,
        isEnabled: Bool = true,
        isPaused: Bool = false,
        createdAt: Date = Date(),
        lastTriggeredAt: Date? = nil,
        triggerCount: Int? = 0,
        isVoiceAnnouncementEnabled: Bool? = false,
        urlTitle: String? = nil
    ) {
        self.id = id
        self.name = name
        self.trigger = trigger
        self.action = action
        self.isEnabled = isEnabled
        self.isPaused = isPaused
        self.createdAt = createdAt
        self.lastTriggeredAt = lastTriggeredAt
        self.triggerCount = triggerCount
        self.isVoiceAnnouncementEnabled = isVoiceAnnouncementEnabled
        self.urlTitle = urlTitle
        
        if case .countdown(let totalSeconds) = trigger {
            self.countdownRemainingSeconds = totalSeconds
        } else {
            self.countdownRemainingSeconds = nil
        }
    }
    
    public func calculateNextTriggerDate(from baseDate: Date = Date()) -> Date? {
        guard isEnabled && !isPaused else { return nil }
        let calendar = Calendar.current
        
        switch trigger {
        case .once(let date):
            return date
        case .countdown(let totalSeconds):
            let remaining = countdownRemainingSeconds ?? totalSeconds
            return baseDate.addingTimeInterval(TimeInterval(remaining))
            
        case .daily(let hour, let minute):
            var comps = calendar.dateComponents([.year, .month, .day], from: baseDate)
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            guard let targetToday = calendar.date(from: comps) else { return nil }
            if targetToday > baseDate {
                return targetToday
            } else {
                return calendar.date(byAdding: .day, value: 1, to: targetToday)
            }
            
        case .weekly(let weekdays, let hour, let minute):
            return TriggerType.nextOccurrence(weekdays: weekdays, hour: hour, minute: minute, from: baseDate, calendar: calendar)
            
        case .interval(let intervalSeconds):
            let last = lastTriggeredAt ?? createdAt
            let elapsed = baseDate.timeIntervalSince(last)
            if elapsed < 0 {
                // last 在未来（极罕见），直接返回 last + 一个周期
                return last.addingTimeInterval(TimeInterval(intervalSeconds))
            }
            // 对齐到真实下一个周期：last + (已过完整周期数 + 1) * interval
            let cyclesPassed = Int(elapsed / Double(intervalSeconds))
            return last.addingTimeInterval(Double(cyclesPassed + 1) * Double(intervalSeconds))
        }
    }
    
    public var lastTriggeredDescription: String? {
        guard let date = lastTriggeredAt else { return nil }
        let interval = Int(Date().timeIntervalSince(date))
        if interval < 60 {
            return "刚刚"
        } else if interval < 3600 {
            return "\(interval / 60)分钟前"
        } else {
            let formatter = DateFormatter()
            formatter.dateFormat = "MM-dd HH:mm"
            return formatter.string(from: date)
        }
    }
    
    public static func sanitizeURLString(_ input: String) -> (url: URL?, formatted: String) {
        var str = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !str.hasPrefix("http://") && !str.hasPrefix("https://") {
            str = "https://" + str
        }
        return (URL(string: str), str)
    }
}
