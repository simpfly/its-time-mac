import Foundation

public enum ParsedActionHint: Equatable {
    case soundOnly
    case playAudio(name: String, path: String)
    case openURL(url: String)
}

public struct ParsedTimeResult: Equatable {
    public enum TargetMode: Equatable {
        case countdown(minutes: Int, seconds: Int)
        case daily(hour: Int, minute: Int)
        case weekly(weekdays: [Int], hour: Int, minute: Int)
        case interval(minutes: Int, seconds: Int)
    }
    
    public let mode: TargetMode
    public let cleanedTitle: String
    public let matchedText: String
    public let summaryText: String
    public let actionHint: ParsedActionHint?
    public let voiceAnnouncement: Bool
    public let isDailyRepeat: Bool
    public let isWeeklyRepeat: Bool
    
    public init(
        mode: TargetMode,
        cleanedTitle: String,
        matchedText: String,
        summaryText: String,
        actionHint: ParsedActionHint? = nil,
        voiceAnnouncement: Bool = false,
        isDailyRepeat: Bool = false,
        isWeeklyRepeat: Bool = false
    ) {
        self.mode = mode
        self.cleanedTitle = cleanedTitle
        self.matchedText = matchedText
        self.summaryText = summaryText
        self.actionHint = actionHint
        self.voiceAnnouncement = voiceAnnouncement
        self.isDailyRepeat = isDailyRepeat
        self.isWeeklyRepeat = isWeeklyRepeat
    }
}

public final class NaturalLanguageTimeParser {
    
    public static let shared = NaturalLanguageTimeParser()
    
    public init() {}
    
    /// 解析输入文本，返回识别出的时间模式、净化后的标题与动作提示
    public func parse(_ text: String) -> ParsedTimeResult? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        
        // 多行清单保护：将 1. / 2. / - 开头的清单行单独保留，仅对非清单行提取时间与动作指令
        let lines = trimmed.components(separatedBy: .newlines)
        let hasMultiLine = lines.count > 1
        var nonChecklistLines: [String] = []
        var checklistLines: [String] = []
        if hasMultiLine {
            for line in lines {
                let t = line.trimmingCharacters(in: .whitespaces)
                if isChecklistLine(t) {
                    checklistLines.append(line)
                } else {
                    nonChecklistLines.append(line)
                }
            }
        }
        
        let targetForParsing = (!checklistLines.isEmpty)
            ? nonChecklistLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            : trimmed
        guard !targetForParsing.isEmpty else { return nil }
        
        // 优先级 1: 每周固定星期N + 时刻（需在 parseInterval 之前，避免 "每周..." 被误判为间隔循环）
        var baseResult = parseWeeklyTime(targetForParsing)
        // 优先级 2: 循环间隔（包含 "每" / "每隔" / "every"）
        if baseResult == nil {
            baseResult = parseInterval(targetForParsing)
        }
        // 优先级 3: 每日定时 / 钟点时刻
        if baseResult == nil {
            baseResult = parseDailyTime(targetForParsing)
        }
        // 优先级 4: 倒计时 / 相对时长
        if baseResult == nil {
            baseResult = parseCountdown(targetForParsing)
        }
        
        guard let result = baseResult else { return nil }
        
        let (titleAfterAction, actionHint, voiceOn) = extractActionAndVoice(from: result.cleanedTitle)
        let mergedTitle: String
        if checklistLines.isEmpty {
            mergedTitle = titleAfterAction
        } else if titleAfterAction.isEmpty {
            mergedTitle = checklistLines.joined(separator: "\n")
        } else {
            mergedTitle = ([titleAfterAction] + checklistLines).joined(separator: "\n")
        }
        
        let dailyFlag = result.isDailyRepeat
            || result.matchedText.contains("每天")
            || result.matchedText.contains("每日")
            || result.matchedText.lowercased().contains("daily")
            || result.matchedText.lowercased().contains("every day")
        
        return ParsedTimeResult(
            mode: result.mode,
            cleanedTitle: mergedTitle,
            matchedText: result.matchedText,
            summaryText: result.summaryText,
            actionHint: actionHint,
            voiceAnnouncement: voiceOn,
            isDailyRepeat: dailyFlag,
            isWeeklyRepeat: result.isWeeklyRepeat
        )
    }

    private func isChecklistLine(_ line: String) -> Bool {
        if line.hasPrefix("-") {
            return !line.dropFirst().trimmingCharacters(in: .whitespaces).isEmpty
        }
        if let dotIndex = line.firstIndex(of: "."), dotIndex > line.startIndex {
            let prefix = line[..<dotIndex]
            if prefix.allSatisfy(\.isNumber) {
                let afterDot = line.index(after: dotIndex)
                if afterDot < line.endIndex, line[afterDot].isNumber { return false }
                return !line[afterDot...].trimmingCharacters(in: .whitespaces).isEmpty
            }
        }
        return false
    }

    private func extractActionAndVoice(from title: String) -> (cleanedTitle: String, actionHint: ParsedActionHint?, voice: Bool) {
        var text = title
        var actionHint: ParsedActionHint? = nil
        var voice = false
        
        // 1. 识别 URL (https://... / http://...)
        if let urlRegex = try? NSRegularExpression(pattern: #"https?://[^\s]+"#, options: .caseInsensitive),
           let match = urlRegex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count)),
           let range = Range(match.range, in: text) {
            let urlStr = String(text[range])
            actionHint = .openURL(url: urlStr)
            text.removeSubrange(range)
            for kw in ["打开链接", "打开网址", "打开", "链接"] {
                text = text.replacingOccurrences(of: kw, with: " ")
            }
        }
        
        // 2. 识别语音播报开关
        for kw in ["语音播报", "语音提醒", "语音读出", "读出来"] {
            if text.contains(kw) {
                voice = true
                text = text.replacingOccurrences(of: kw, with: " ")
            }
        }
        
        // 3. 识别内置音频（需带动作意图词或直接命中音频名称）
        if actionHint == nil {
            if text.contains("眼保健操") && (text.contains("播放") || text.contains("播") || text.contains("放") || text.contains("做")) {
                actionHint = .playAudio(name: "眼保健操", path: "Resources/Audio/眼保健操.mp3")
                for kw in ["播放眼保健操", "播眼保健操", "放眼保健操"] {
                    text = text.replacingOccurrences(of: kw, with: " ")
                }
            } else if text.contains("八段锦") {
                actionHint = .playAudio(name: "八段锦口令", path: "Resources/Audio/健身气功八段锦口令.mp3")
                for kw in ["播放健身气功八段锦口令", "播放八段锦口令", "播放八段锦", "播八段锦", "放八段锦"] {
                    text = text.replacingOccurrences(of: kw, with: " ")
                }
            }
        }
        
        // 4. 识别声音通知
        if actionHint == nil {
            for kw in ["声音通知", "声音提醒", "只响铃", "响铃", "铃声"] {
                if text.contains(kw) {
                    actionHint = .soundOnly
                    text = text.replacingOccurrences(of: kw, with: " ")
                    break
                }
            }
        }
        
        let cleaned = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,，、:：—"))
        return (cleaned, actionHint, voice)
    }
    
    // MARK: - 0. 每周固定星期N解析 (Weekly)
    private func parseWeeklyTime(_ text: String) -> ParsedTimeResult? {
        guard let weekdayMatch = matchWeekdayExpression(in: text) else {
            return nil
        }
        
        // 用非空白占位符等长替换星期表达，确保时刻匹配的 range 不与星期 range 重叠且坐标完全一致
        var remainder = text
        if let r = Range(weekdayMatch.range, in: text) {
            let placeholder = String(repeating: "\u{FFFC}", count: r.upperBound.utf16Offset(in: text) - r.lowerBound.utf16Offset(in: text))
            remainder.replaceSubrange(r, with: placeholder)
        }
        
        guard let clock = extractClockTime(from: remainder) else {
            return nil
        }
        
        let timeStr = String(format: "%02d:%02d", clock.hour, clock.minute)
        let summaryPrefix: String
        if weekdayMatch.isRepeat {
            summaryPrefix = TriggerType.formatWeekdays(weekdayMatch.weekdays)
        } else {
            let names = weekdayMatch.weekdays.map { "周" + TriggerType.shortWeekdayName(for: $0) }
            summaryPrefix = names.joined(separator: "、")
        }
        
        let cleaned = cleanTitle(from: text, matchedRanges: [weekdayMatch.range, clock.range])
        let matchedText = "\(weekdayMatch.matchedText) \(clock.matchedText)"
        
        return ParsedTimeResult(
            mode: .weekly(weekdays: weekdayMatch.weekdays, hour: clock.hour, minute: clock.minute),
            cleanedTitle: cleaned,
            matchedText: matchedText,
            summaryText: "\(summaryPrefix) \(timeStr)",
            isWeeklyRepeat: weekdayMatch.isRepeat
        )
    }
    
    private struct WeekdayMatch {
        let weekdays: [Int]
        let isRepeat: Bool
        let range: NSRange
        let matchedText: String
    }
    
    private func matchWeekdayExpression(in text: String) -> WeekdayMatch? {
        // 1. 中文星期表达: 每周一 / 每星期三、五 / 每礼拜五 / 每周末 / 每周工作日 / 周三 / 下周一
        // 注意：数字 1-7 必须排除后面紧跟数字或时间单位（如 "10:00"、"15点"），避免把时刻数字误吃进星期列表
        let cnDayUnit = #"(?:[一二三四五六日天末]|[1-7](?![0-9:：点时分]))"#
        let cnSep = #"(?:\s*[、,，/和及与]\s*(?:周|星期|礼拜)?|\s*(?:周|星期|礼拜))"#
        let cnPattern = #"(每周|每星期|每礼拜|下周|下星期|下礼拜|本周|这周|周|星期|礼拜)\s*(工作日|周末|"# + cnDayUnit + #"(?:"# + cnSep + cnDayUnit + #"|[一二三四五六日天末])*)"#
        if let regex = try? NSRegularExpression(pattern: cnPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count)),
           let prefixRange = Range(match.range(at: 1), in: text),
           let bodyRange = Range(match.range(at: 2), in: text) {
            let prefix = String(text[prefixRange])
            let body = String(text[bodyRange])
            let normalizedBody = (prefix.hasSuffix("周") && body == "末") ? "周末" : body
            let weekdays = parseChineseWeekdays(normalizedBody)
            if !weekdays.isEmpty {
                let isRepeat = prefix.hasPrefix("每")
                let matched = (text as NSString).substring(with: match.range)
                return WeekdayMatch(weekdays: weekdays, isRepeat: isRepeat, range: match.range, matchedText: matched)
            }
        }
        
        // 2. 英文星期表达: every Monday / every Mon, Wed, Fri / every weekday / on Friday
        let enToken = #"(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tues?|wed|thu(?:rs?)?|fri|sat|sun|weekdays?|weekends?)"#
        let enPattern = #"(?:(every|next|on)\s+)?("# + enToken + #"(?:\s*(?:,|/|&|\band\b)\s*"# + enToken + #")*)(?=\b)"#
        if let regex = try? NSRegularExpression(pattern: enPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count)),
           let bodyRange = Range(match.range(at: 2), in: text) {
            let prefix: String
            if match.range(at: 1).location != NSNotFound, let r = Range(match.range(at: 1), in: text) {
                prefix = String(text[r]).lowercased()
            } else {
                prefix = ""
            }
            let body = String(text[bodyRange])
            let weekdays = parseEnglishWeekdays(body)
            if !weekdays.isEmpty {
                let isRepeat = (prefix == "every")
                let matched = (text as NSString).substring(with: match.range)
                return WeekdayMatch(weekdays: weekdays, isRepeat: isRepeat, range: match.range, matchedText: matched)
            }
        }
        
        return nil
    }
    
    private func parseChineseWeekdays(_ body: String) -> [Int] {
        if body.contains("工作日") {
            return [2, 3, 4, 5, 6]
        }
        if body.contains("周末") {
            return [7, 1]
        }
        var days: [Int] = []
        for ch in body {
            switch ch {
            case "一", "1": days.append(2)
            case "二", "2": days.append(3)
            case "三", "3": days.append(4)
            case "四", "4": days.append(5)
            case "五", "5": days.append(6)
            case "六", "6": days.append(7)
            case "日", "天", "末", "7": days.append(1)
            default: break
            }
        }
        return TriggerType.normalizedWeekdays(days)
    }
    
    private func parseEnglishWeekdays(_ body: String) -> [Int] {
        let lower = body.lowercased()
        var days: [Int] = []
        let mapping: [(String, [Int])] = [
            ("weekdays", [2, 3, 4, 5, 6]),
            ("weekday", [2, 3, 4, 5, 6]),
            ("weekends", [7, 1]),
            ("weekend", [7, 1]),
            ("monday", [2]), ("mon", [2]),
            ("tuesday", [3]), ("tues", [3]), ("tue", [3]),
            ("wednesday", [4]), ("wed", [4]),
            ("thursday", [5]), ("thurs", [5]), ("thur", [5]), ("thu", [5]),
            ("friday", [6]), ("fri", [6]),
            ("saturday", [7]), ("sat", [7]),
            ("sunday", [1]), ("sun", [1])
        ]
        // 按单词边界拆分匹配，避免误匹配
        let tokens = lower.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        for token in tokens {
            if let hit = mapping.first(where: { $0.0 == token }) {
                days.append(contentsOf: hit.1)
            }
        }
        return TriggerType.normalizedWeekdays(days)
    }
    
    // MARK: - 1. 循环间隔解析 (Interval)
    private func parseInterval(_ text: String) -> ParsedTimeResult? {
        // 匹配 "每" / "每隔" / "every" 紧随时间
        let pattern = #"(每隔?|循环|every)\s*([0-9一二两三四五六七八九十半\.]+\s*(?:小时|个半小时|小时半|分钟|分|秒|hours?|hrs?|minutes?|mins?|seconds?|secs?|h|m|s)?(?:\s*[0-9一二两三四五六七八九十半\.]+\s*(?:分钟|分|秒|mins?|secs?|m|s))?)"#
        
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count)) else {
            return nil
        }
        
        let fullMatchedString = (text as NSString).substring(with: match.range)
        guard let durationRange = Range(match.range(at: 2), in: text) else { return nil }
        let durationString = String(text[durationRange])
        
        guard let (minutes, seconds) = parseDurationString(durationString), (minutes > 0 || seconds > 0) else {
            return nil
        }
        
        let cleaned = cleanTitle(from: text, matchedRange: match.range)
        let summary: String
        if minutes >= 60 && minutes % 60 == 0 && seconds == 0 {
            summary = "每\(minutes / 60)小时"
        } else if minutes > 0 && seconds > 0 {
            summary = "每\(minutes)分\(seconds)秒"
        } else if minutes > 0 {
            summary = "每\(minutes)分钟"
        } else {
            summary = "每\(seconds)秒"
        }
        
        return ParsedTimeResult(
            mode: .interval(minutes: minutes, seconds: seconds),
            cleanedTitle: cleaned,
            matchedText: fullMatchedString,
            summaryText: summary
        )
    }
    
    // MARK: - 2. 每日定时时刻解析 (Daily)
    private func parseDailyTime(_ text: String) -> ParsedTimeResult? {
        guard let clock = extractClockTime(from: text) else {
            return nil
        }
        let cleaned = cleanTitle(from: text, matchedRange: clock.range)
        let timeStr = String(format: "%02d:%02d", clock.hour, clock.minute)
        let summary = clock.hasDailyPrefix ? "每天 \(timeStr)" : timeStr
        return ParsedTimeResult(
            mode: .daily(hour: clock.hour, minute: clock.minute),
            cleanedTitle: cleaned,
            matchedText: clock.matchedText,
            summaryText: summary
        )
    }
    
    private struct ClockTimeMatch {
        let hour: Int
        let minute: Int
        let range: NSRange
        let matchedText: String
        let hasDailyPrefix: Bool
    }
    
    /// 从文本中提取钟点时刻（支持 HH:mm、英文 am/pm、中文 X点Y分/半/刻）
    private func extractClockTime(from text: String) -> ClockTimeMatch? {
        // A. 匹配 HH:mm 格式 (例如 9:30, 09:30, 15:45, 18:00, 3:30pm, 10:00am)
        let colonPattern = #"(每天|每日|今天|今日|明天|明早|明日|后天)?\s*(清晨|早晨|早上|上午|中午|下午|傍晚|晚上|夜里|今晚|凌晨)?\s*([0-2]?[0-9])\s*[:：]\s*([0-5][0-9])\s*(am|pm)?"#
        if let regex = try? NSRegularExpression(pattern: colonPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count)) {
            
            let fullMatchedString = (text as NSString).substring(with: match.range)
            var hour = 0
            var minute = 0
            
            var periodModifier: String? = nil
            if match.range(at: 2).location != NSNotFound, let r = Range(match.range(at: 2), in: text) {
                periodModifier = String(text[r])
            }
            if let hrRange = Range(match.range(at: 3), in: text), let h = Int(text[hrRange]) {
                hour = h
            }
            if let minRange = Range(match.range(at: 4), in: text), let m = Int(text[minRange]) {
                minute = m
            }
            
            var ampm: String? = nil
            if match.range(at: 5).location != NSNotFound, let r = Range(match.range(at: 5), in: text) {
                ampm = String(text[r]).lowercased()
            }
            
            if let p = ampm {
                hour = adjustHourForPeriod(hour: hour, period: p)
            } else if let period = periodModifier {
                hour = adjustHourForPeriod(hour: hour, period: period)
            } else {
                hour = inferAmbiguousHour(hour: hour)
            }
            
            if hour >= 0 && hour < 24 && minute >= 0 && minute < 60 {
                return ClockTimeMatch(
                    hour: hour,
                    minute: minute,
                    range: match.range,
                    matchedText: fullMatchedString,
                    hasDailyPrefix: true
                )
            }
        }
        
        // B. 匹配英文简写时间 (如 3pm, 11am, 3:30pm)
        let englishPattern = #"(每天|每日|今天|今日|明天|明早|明日|后天)?\s*([0-1]?[0-9])\s*(am|pm)"#
        if let regex = try? NSRegularExpression(pattern: englishPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count)) {
            
            let fullMatchedString = (text as NSString).substring(with: match.range)
            var hour = 0
            if let hrRange = Range(match.range(at: 2), in: text), let h = Int(text[hrRange]) {
                hour = h
            }
            if let ampmRange = Range(match.range(at: 3), in: text) {
                let ampm = String(text[ampmRange]).lowercased()
                hour = adjustHourForPeriod(hour: hour, period: ampm)
            }
            
            if hour >= 0 && hour < 24 {
                return ClockTimeMatch(
                    hour: hour,
                    minute: 0,
                    range: match.range,
                    matchedText: fullMatchedString,
                    hasDailyPrefix: true
                )
            }
        }
        
        // C. 匹配中文日常时刻 (如 下午3点半, 晚上8点, 上午9点20分, 10点半, 每天8点, 3点开会, 两点半)
        let chineseTimePattern = #"(每天|每日|今天|今日|明天|明早|明日|后天)?\s*(清晨|早晨|早上|上午|中午|下午|傍晚|晚上|夜里|今晚|凌晨)?\s*([0-9一二两三四五六七八九十]+)\s*(?:点|时)\s*(?:([0-9一二两三四五六七八九十]+)\s*分?|半|一刻|三刻)?"#
        if let regex = try? NSRegularExpression(pattern: chineseTimePattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count)) {
            
            let fullMatchedString = (text as NSString).substring(with: match.range)
            
            let hasDailyOrDate = match.range(at: 1).location != NSNotFound
            let hasPeriod = match.range(at: 2).location != NSNotFound
            
            // 只要出现点/时或有时段/日期修饰
            if hasDailyOrDate || hasPeriod || fullMatchedString.contains("点") || fullMatchedString.contains("时") {
                var periodModifier: String? = nil
                if hasPeriod, let r = Range(match.range(at: 2), in: text) {
                    periodModifier = String(text[r])
                }
                
                var rawHour = 0
                if let hrRange = Range(match.range(at: 3), in: text) {
                    let hrStr = String(text[hrRange])
                    rawHour = parseNumber(hrStr) ?? -1
                }
                
                var minute = 0
                if match.range(at: 4).location != NSNotFound, let minRange = Range(match.range(at: 4), in: text) {
                    let minStr = String(text[minRange])
                    minute = parseNumber(minStr) ?? 0
                } else if fullMatchedString.contains("半") {
                    minute = 30
                } else if fullMatchedString.contains("一刻") {
                    minute = 15
                } else if fullMatchedString.contains("三刻") {
                    minute = 45
                }
                
                if rawHour >= 0 && rawHour <= 24 {
                    var hour = rawHour
                    if let period = periodModifier {
                        hour = adjustHourForPeriod(hour: hour, period: period)
                    } else {
                        // 无上下午时段词时，做常识性推断（1..6 点推断为下午）
                        hour = inferAmbiguousHour(hour: hour)
                    }
                    if hour == 24 { hour = 0 }
                    
                    if hour >= 0 && hour < 24 && minute >= 0 && minute < 60 {
                        return ClockTimeMatch(
                            hour: hour,
                            minute: minute,
                            range: match.range,
                            matchedText: fullMatchedString,
                            hasDailyPrefix: false
                        )
                    }
                }
            }
        }
        
        return nil
    }
    
    // MARK: - 3. 倒计时解析 (Countdown)
    private func parseCountdown(_ text: String) -> ParsedTimeResult? {
        // 支持：
        // 25分钟后, 25分钟, 1小时30分钟, 半小时后, 一刻钟后, 30s后, in 10 mins
        let pattern = #"(?:倒计时|in)?\s*([0-9一二两三四五六七八九十半\.]+\s*(?:个半小时|小时半|小时|刻钟|分钟|分|秒|hours?|hrs?|minutes?|mins?|seconds?|secs?|h|m|s)|(?:一|三)刻钟)(?:\s*([0-9一二两三四五六七八九十半\.]+\s*(?:分钟|分|秒|mins?|secs?|m|s)))?\s*(?:后|提醒我)?"#
        
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return nil
        }
        
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count))
        for match in matches {
            let fullMatchedString = (text as NSString).substring(with: match.range)
            
            // 确保不是空匹配
            let trimmedMatch = fullMatchedString.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedMatch.isEmpty else { continue }
            
            // 必须包含有效的时间单位，防止误判
            let hasValidUnit = ["小时", "刻钟", "分", "秒", "hour", "hr", "min", "sec", "h", "m", "s", "半"].contains {
                trimmedMatch.lowercased().contains($0)
            }
            guard hasValidUnit else { continue }
            
            guard let (minutes, seconds) = parseDurationString(trimmedMatch), (minutes > 0 || seconds > 0) else {
                continue
            }
            
            let cleaned = cleanTitle(from: text, matchedRange: match.range)
            let summary: String
            if minutes >= 60 && minutes % 60 == 0 && seconds == 0 {
                summary = "\(minutes / 60)小时"
            } else if minutes > 0 && seconds > 0 {
                summary = "\(minutes)分\(seconds)秒"
            } else if minutes > 0 {
                summary = "\(minutes)分钟"
            } else {
                summary = "\(seconds)秒"
            }
            
            return ParsedTimeResult(
                mode: .countdown(minutes: minutes, seconds: seconds),
                cleanedTitle: cleaned,
                matchedText: fullMatchedString,
                summaryText: summary
            )
        }
        
        return nil
    }
    
    // MARK: - 辅助方法：解析持续时长 (返回分与秒)
    private func parseDurationString(_ rawString: String) -> (minutes: Int, seconds: Int)? {
        let str = rawString.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        
        var totalSeconds = 0
        
        // 特殊处理 "半小时" / "一刻钟" / "三刻钟"
        if str.contains("三刻钟") {
            return (45, 0)
        }
        if str.contains("一刻钟") {
            return (15, 0)
        }
        if str.contains("半小时") || str.contains("半个钟") || str.contains("小时半") {
            if str.contains("1个半小时") || str.contains("一个半小时") || str.contains("1小时半") || str.contains("一小时半") {
                return (90, 0)
            }
            if str.contains("2个半小时") || str.contains("两个半小时") || str.contains("2小时半") || str.contains("两小时半") {
                return (150, 0)
            }
            return (30, 0)
        }
        
        // 匹配小时 (X小时 / Xh / X hours)
        let hrRegex = try? NSRegularExpression(pattern: #"([0-9一二两三四五六七八九十\.]+)\s*(?:个?小时|hours?|hrs?|h)"#, options: .caseInsensitive)
        if let match = hrRegex?.firstMatch(in: str, options: [], range: NSRange(location: 0, length: str.utf16.count)),
           let r = Range(match.range(at: 1), in: str) {
            let numStr = String(str[r])
            if let val = Double(numStr) {
                totalSeconds += Int(val * 3600)
            } else if let num = parseNumber(numStr) {
                totalSeconds += num * 3600
            }
        }
        
        // 匹配分钟 (X分钟 / X分 / Xm / X mins)
        let minRegex = try? NSRegularExpression(pattern: #"([0-9一二两三四五六七八九十\.]+)\s*(?:分钟|分|minutes?|mins?|m(?!s))"#, options: .caseInsensitive)
        if let match = minRegex?.firstMatch(in: str, options: [], range: NSRange(location: 0, length: str.utf16.count)),
           let r = Range(match.range(at: 1), in: str) {
            let numStr = String(str[r])
            if let val = Double(numStr) {
                totalSeconds += Int(val * 60)
            } else if let num = parseNumber(numStr) {
                totalSeconds += num * 60
            }
        }
        
        // 匹配秒 (X秒 / Xs / X secs)
        let secRegex = try? NSRegularExpression(pattern: #"([0-9一二两三四五六七八九十\.]+)\s*(?:秒钟|秒|seconds?|secs?|s)"#, options: .caseInsensitive)
        if let match = secRegex?.firstMatch(in: str, options: [], range: NSRange(location: 0, length: str.utf16.count)),
           let r = Range(match.range(at: 1), in: str) {
            let numStr = String(str[r])
            if let val = Double(numStr) {
                totalSeconds += Int(val)
            } else if let num = parseNumber(numStr) {
                totalSeconds += num
            }
        }
        
        if totalSeconds > 0 {
            let m = totalSeconds / 60
            let s = totalSeconds % 60
            return (m, s)
        }
        
        return nil
    }
    
    // MARK: - 辅助方法：中文与阿拉伯数字解析
    private func parseNumber(_ text: String) -> Int? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let intVal = Int(clean) {
            return intVal
        }
        
        // 中文数字转换 (1-99)
        let dict: [Character: Int] = [
            "零": 0, "一": 1, "二": 2, "两": 2, "三": 3,
            "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9
        ]
        
        if clean == "十" { return 10 }
        if clean.count == 2 {
            if clean.hasPrefix("十") {
                let second = clean.suffix(1).first!
                return 10 + (dict[second] ?? 0)
            } else if clean.hasSuffix("十") {
                let first = clean.prefix(1).first!
                return (dict[first] ?? 1) * 10
            }
        } else if clean.count == 3 && clean.contains("十") {
            let chars = Array(clean)
            let tens = dict[chars[0]] ?? 1
            let ones = dict[chars[2]] ?? 0
            return tens * 10 + ones
        } else if clean.count == 1, let v = dict[clean.first!] {
            return v
        }
        
        return nil
    }
    
    // MARK: - 辅助方法：时段调整 (上下午/晚上/am/pm)
    private func adjustHourForPeriod(hour: Int, period: String) -> Int {
        var h = hour
        let p = period.lowercased()
        if p.contains("下午") || p.contains("晚上") || p.contains("傍晚") || p.contains("夜里") || p.contains("今晚") || p == "pm" {
            if h < 12 {
                h += 12
            }
        } else if p.contains("中午") {
            if h < 11 {
                h += 12
            }
        } else if p.contains("清晨") || p.contains("早晨") || p.contains("早上") || p.contains("上午") || p.contains("明早") || p == "am" {
            if h == 12 {
                h = 0
            }
        } else if p.contains("凌晨") {
            if h == 12 {
                h = 0
            }
        }
        return h
    }
    
    /// 当用户未指定上下午时段词时，按人类作息常识智能推断（1..6 点常识推断为下午）
    private func inferAmbiguousHour(hour: Int) -> Int {
        if hour >= 1 && hour <= 6 {
            return hour + 12
        }
        return hour
    }
    
    // MARK: - 辅助方法：清洗标题
    private func cleanTitle(from originalText: String, matchedRange: NSRange) -> String {
        cleanTitle(from: originalText, matchedRanges: [matchedRange])
    }
    
    private func cleanTitle(from originalText: String, matchedRanges: [NSRange]) -> String {
        var result = originalText
        // 从后往前移除区间，避免索引偏移
        let sortedRanges = matchedRanges
            .filter { $0.location != NSNotFound && $0.length > 0 }
            .sorted { $0.location > $1.location }
        for nsRange in sortedRanges {
            if let r = Range(nsRange, in: result) {
                result.removeSubrange(r)
            }
        }
        
        // 剔除常见的关联前缀后缀，例如 "今天"、"明天"、"后天"、"后"、"提醒我"、"去"、"准备" 等连词
        var cleaned = result.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripKeywords = [
            "今天", "今日", "明天", "明日", "明早", "后天", "每天", "每日", "每周",
            "后", "提醒我", "提醒", "记得", "开始", "到期", "准时"
        ]
        
        var changed = true
        while changed {
            changed = false
            for kw in stripKeywords {
                if cleaned.hasPrefix(kw) {
                    cleaned = String(cleaned.dropFirst(kw.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    changed = true
                }
                if cleaned.hasSuffix(kw) {
                    cleaned = String(cleaned.dropLast(kw.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    changed = true
                }
            }
        }
        
        // 去除多余标点与空白（保留开头的 `-` 以便支持 Checklist 前缀）
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: " ,，、:：—"))
        return cleaned
    }
}
