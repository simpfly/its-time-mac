import XCTest
@testable import itstime

final class TriggerCalculationTests: XCTestCase {
    
    // MARK: - 倒计时计算与状态流转
    func testCountdownNextTriggerDate() {
        let baseDate = Date(timeIntervalSince1970: 1700000000)
        
        // 1. 正常启用状态的倒计时
        let task = ScheduleTask(
            name: "深度专注",
            trigger: .countdown(totalSeconds: 1500), // 25分钟
            isEnabled: true,
            isPaused: false
        )
        let nextDate = task.calculateNextTriggerDate(from: baseDate)
        XCTAssertNotNil(nextDate)
        XCTAssertEqual(nextDate?.timeIntervalSince(baseDate), 1500)
        
        // 2. 暂停状态应返回 nil
        var pausedTask = task
        pausedTask.isPaused = true
        XCTAssertNil(pausedTask.calculateNextTriggerDate(from: baseDate))
        
        // 3. 禁用状态应返回 nil
        var disabledTask = task
        disabledTask.isEnabled = false
        XCTAssertNil(disabledTask.calculateNextTriggerDate(from: baseDate))
        
        // 4. 进行中的倒计时（已流逝部分时间）
        var runningTask = task
        runningTask.countdownRemainingSeconds = 300 // 剩余 5 分钟
        let runningNext = runningTask.calculateNextTriggerDate(from: baseDate)
        XCTAssertEqual(runningNext?.timeIntervalSince(baseDate), 300)
    }
    
    // MARK: - 每日固定时刻（当天未过 vs 当天已过）
    func testDailyScheduleNextTriggerDate() {
        var calendar = Calendar.current
        calendar.timeZone = TimeZone.current
        
        // 设定基准日期为 2026-11-23 10:00:00
        var baseComponents = DateComponents()
        baseComponents.year = 2026
        baseComponents.month = 11
        baseComponents.day = 23
        baseComponents.hour = 10
        baseComponents.minute = 0
        baseComponents.second = 0
        guard let baseDate = calendar.date(from: baseComponents) else {
            XCTFail("无法生成基准测试日期")
            return
        }
        
        // 1. 当天未来时刻：16:00 (尚未到)，应返回今天的 16:00
        let afternoonTask = ScheduleTask(
            name: "八段锦",
            trigger: .daily(hour: 16, minute: 0),
            isEnabled: true
        )
        let afternoonNext = afternoonTask.calculateNextTriggerDate(from: baseDate)
        XCTAssertNotNil(afternoonNext)
        let afternoonComps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: afternoonNext!)
        XCTAssertEqual(afternoonComps.year, 2026)
        XCTAssertEqual(afternoonComps.month, 11)
        XCTAssertEqual(afternoonComps.day, 23)
        XCTAssertEqual(afternoonComps.hour, 16)
        XCTAssertEqual(afternoonComps.minute, 0)
        
        // 2. 当天已过时刻：09:30 (已过)，应返回明天的 09:30 (2026-11-24)
        let morningTask = ScheduleTask(
            name: "团队晨会",
            trigger: .daily(hour: 9, minute: 30),
            isEnabled: true
        )
        let morningNext = morningTask.calculateNextTriggerDate(from: baseDate)
        XCTAssertNotNil(morningNext)
        let morningComps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: morningNext!)
        XCTAssertEqual(morningComps.year, 2026)
        XCTAssertEqual(morningComps.month, 11)
        XCTAssertEqual(morningComps.day, 24)
        XCTAssertEqual(morningComps.hour, 9)
        XCTAssertEqual(morningComps.minute, 30)
    }
    
    // MARK: - 循环间隔（Interval）触发计算
    func testIntervalNextTriggerDate() {
        let baseDate = Date(timeIntervalSince1970: 1700000000)
        
        // 1. 从未触发过，基于 createdAt 顺延
        let task = ScheduleTask(
            name: "护眼提醒",
            trigger: .interval(intervalSeconds: 1800), // 30分钟
            isEnabled: true,
            createdAt: baseDate
        )
        let firstNext = task.calculateNextTriggerDate(from: baseDate)
        XCTAssertEqual(firstNext?.timeIntervalSince(baseDate), 1800)
        
        // 2. 已触发过，基于 lastTriggeredAt 顺延
        var triggeredTask = task
        let lastTriggerTime = baseDate.addingTimeInterval(600)
        triggeredTask.lastTriggeredAt = lastTriggerTime
        let secondNext = triggeredTask.calculateNextTriggerDate(from: baseDate)
        XCTAssertEqual(secondNext?.timeIntervalSince(lastTriggerTime), 1800)
    }
    
    // MARK: - 触发器展示文本格式化（包容神经多样性与清晰度）
    func testTriggerDisplayTitle() {
        // 倒计时
        XCTAssertEqual(TriggerType.countdown(totalSeconds: 1500).displayTitle, "25 分钟")
        XCTAssertEqual(TriggerType.countdown(totalSeconds: 90).displayTitle, "1分30秒")
        XCTAssertEqual(TriggerType.countdown(totalSeconds: 45).displayTitle, "0分45秒")
        
        // 每日固定时刻
        XCTAssertEqual(TriggerType.daily(hour: 9, minute: 5).displayTitle, "每天 09:05")
        XCTAssertEqual(TriggerType.daily(hour: 18, minute: 30).displayTitle, "每天 18:30")
        
        // 循环间隔
        XCTAssertEqual(TriggerType.interval(intervalSeconds: 30).displayTitle, "每 30 秒")
        XCTAssertEqual(TriggerType.interval(intervalSeconds: 1800).displayTitle, "每 30 分钟")
        XCTAssertEqual(TriggerType.interval(intervalSeconds: 7200).displayTitle, "每 2 小时")
        XCTAssertEqual(TriggerType.interval(intervalSeconds: 90).displayTitle, "每 1分30秒")
    }
    
    // MARK: - 单次定时最近未来时刻计算
    func testNextOccurrenceForOnceTimer() {
        let calendar = Calendar.current
        var baseComps = DateComponents()
        baseComps.year = 2026
        baseComps.month = 11
        baseComps.day = 30
        baseComps.hour = 14
        baseComps.minute = 0
        baseComps.second = 0
        guard let now = calendar.date(from: baseComps) else {
            XCTFail("无法生成基准测试时间")
            return
        }
        
        // 1. 今天尚未到达的时刻 -> 应返回今天 18:30
        let sameDay = TriggerType.nextOccurrence(hour: 18, minute: 30, from: now, calendar: calendar)
        let sameDayComps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: sameDay)
        XCTAssertEqual(sameDayComps.day, 30)
        XCTAssertEqual(sameDayComps.hour, 18)
        XCTAssertEqual(sameDayComps.minute, 30)
        
        // 2. 今天已过的时刻 -> 应顺延到明天 09:00
        let nextDay = TriggerType.nextOccurrence(hour: 9, minute: 0, from: now, calendar: calendar)
        let nextDayComps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: nextDay)
        XCTAssertEqual(nextDayComps.month, 12)
        XCTAssertEqual(nextDayComps.day, 1)
        XCTAssertEqual(nextDayComps.hour, 9)
        XCTAssertEqual(nextDayComps.minute, 0)
    }
    
    // MARK: - 每周定时（Weekly）触发计算与展示
    func testWeeklyTriggerDisplayAndNextOccurrence() throws {
        XCTAssertEqual(TriggerType.weekly(weekdays: [2], hour: 9, minute: 0).displayTitle, "每周一 09:00")
        XCTAssertEqual(TriggerType.weekly(weekdays: [6, 2, 4], hour: 14, minute: 30).displayTitle, "每周一、三、五 14:30")
        XCTAssertEqual(TriggerType.weekly(weekdays: [2, 3, 4, 5, 6], hour: 9, minute: 30).displayTitle, "每周工作日 09:30")
        XCTAssertEqual(TriggerType.weekly(weekdays: [1, 7], hour: 10, minute: 0).displayTitle, "每周末 10:00")
        
        // 2026-11-30 为周一 (weekday == 2)
        let calendar = Calendar.current
        var baseComps = DateComponents()
        baseComps.year = 2026
        baseComps.month = 11
        baseComps.day = 30
        baseComps.hour = 14
        baseComps.minute = 0
        baseComps.second = 0
        let now = try XCTUnwrap(calendar.date(from: baseComps))
        XCTAssertEqual(calendar.component(.weekday, from: now), 2)
        
        // 1. 每周一 18:00（当天未到）-> 返回 2026-11-30 18:00
        let taskToday = ScheduleTask(name: "周报", trigger: .weekly(weekdays: [2], hour: 18, minute: 0))
        let nextToday = try XCTUnwrap(taskToday.calculateNextTriggerDate(from: now))
        let todayComps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: nextToday)
        XCTAssertEqual(todayComps.day, 30)
        XCTAssertEqual(todayComps.hour, 18)
        
        // 2. 每周一 09:00（当天已过）-> 顺延到下周一 2026-12-07 09:00
        let taskNextWeek = ScheduleTask(name: "晨会", trigger: .weekly(weekdays: [2], hour: 9, minute: 0))
        let nextWeek = try XCTUnwrap(taskNextWeek.calculateNextTriggerDate(from: now))
        let nextWeekComps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: nextWeek)
        XCTAssertEqual(nextWeekComps.month, 12)
        XCTAssertEqual(nextWeekComps.day, 7)
        XCTAssertEqual(nextWeekComps.hour, 9)
        
        // 3. 每周一、三、五 09:00（周一已过）-> 顺延到周三 2026-12-02 09:00
        let taskMWF = ScheduleTask(name: "站会", trigger: .weekly(weekdays: [2, 4, 6], hour: 9, minute: 0))
        let nextWed = try XCTUnwrap(taskMWF.calculateNextTriggerDate(from: now))
        let wedComps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: nextWed)
        XCTAssertEqual(wedComps.month, 12)
        XCTAssertEqual(wedComps.day, 2)
        XCTAssertEqual(wedComps.hour, 9)
        
        // 4. Codable 往返
        let data = try JSONEncoder().encode(taskMWF)
        let decoded = try JSONDecoder().decode(ScheduleTask.self, from: data)
        XCTAssertEqual(decoded.trigger, taskMWF.trigger)
    }

    func testTimedTriggerUnifiedMapping() {
        // 开启重复且全选 7 天 -> .daily
        XCTAssertEqual(
            TriggerType.timedTrigger(isRepeating: true, weekdays: TriggerType.allWeekdays, hour: 9, minute: 30),
            .daily(hour: 9, minute: 30)
        )
        // 开启重复且仅选部分星期 -> .weekly（规范化排序）
        XCTAssertEqual(
            TriggerType.timedTrigger(isRepeating: true, weekdays: [6, 2], hour: 14, minute: 0),
            .weekly(weekdays: [2, 6], hour: 14, minute: 0)
        )
        // 未开启重复 -> .once
        if case .once = TriggerType.timedTrigger(isRepeating: false, weekdays: TriggerType.allWeekdays, hour: 18, minute: 0) {
            // 符合预期
        } else {
            XCTFail("未开启重复应生成 .once")
        }
    }
}
