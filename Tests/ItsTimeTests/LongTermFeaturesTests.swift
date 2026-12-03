import XCTest
@testable import itstime

@MainActor
final class LongTermFeaturesTests: XCTestCase {
    
    func testManagedAudioImportAndOrphanCleanup() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ItsTimeAudioTest_\(UUID().uuidString)", isDirectory: true)
        let sourceDir = tempRoot.appendingPathComponent("Source", isDirectory: true)
        let managedDir = tempRoot.appendingPathComponent("Managed", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: managedDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        
        let file1 = sourceDir.appendingPathComponent("bell.wav")
        let file2 = sourceDir.appendingPathComponent("chime.mp3")
        try Data("audio1".utf8).write(to: file1)
        try Data("audio2".utf8).write(to: file2)
        
        let imported1 = AudioService.importManagedAudio(from: file1, into: managedDir)
        let imported2 = AudioService.importManagedAudio(from: file2, into: managedDir)
        
        XCTAssertTrue(imported1.hasPrefix(managedDir.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: imported1))
        XCTAssertTrue(FileManager.default.fileExists(atPath: imported2))
        
        // 已在托管目录中的文件再次导入应直接复用原路径
        let reimported1 = AudioService.importManagedAudio(from: URL(fileURLWithPath: imported1), into: managedDir)
        XCTAssertEqual(reimported1, imported1)
        
        // 删除 file2 的引用后，孤儿文件应被清理
        AudioService.cleanupOrphanedManagedAudio(referencedPaths: [imported1], in: managedDir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: imported1))
        XCTAssertFalse(FileManager.default.fileExists(atPath: imported2))
    }
    
    func testAppPreferencesDndAndSettings() {
        let prefs = AppPreferences.shared
        let originalPreAlert = prefs.audioPreAlertSeconds
        let originalAvoidance = prefs.avoidanceEnabled
        let originalBehavior = prefs.avoidanceBehavior
        let originalDnd = prefs.dndUntil
        defer {
            prefs.audioPreAlertSeconds = originalPreAlert
            prefs.avoidanceEnabled = originalAvoidance
            prefs.avoidanceBehavior = originalBehavior
            prefs.dndUntil = originalDnd
        }
        
        let now = Date()
        prefs.enableDndForOneHour(from: now)
        XCTAssertTrue(prefs.isDndActive)
        XCTAssertNotNil(prefs.dndRemainingDescription)
        
        prefs.clearDnd()
        XCTAssertFalse(prefs.isDndActive)
        XCTAssertNil(prefs.dndRemainingDescription)
        
        prefs.enableDndUntilTomorrow(from: now)
        XCTAssertTrue(prefs.isDndActive)
        XCTAssertTrue((prefs.dndUntil ?? now) > now)
        
        prefs.audioPreAlertSeconds = 10
        prefs.avoidanceEnabled = true
        prefs.avoidanceBehavior = .silentNotification
        XCTAssertEqual(AppPreferences.shared.audioPreAlertSeconds, 10)
        XCTAssertEqual(AppPreferences.shared.avoidanceBehavior, .silentNotification)
    }
    
    func testDndSkipsTriggerInScheduler() {
        let prefs = AppPreferences.shared
        let originalDnd = prefs.dndUntil
        defer { prefs.dndUntil = originalDnd }
        
        let engine = SchedulerEngine()
        let task = ScheduleTask(
            name: "免打扰测试倒计时",
            trigger: .countdown(totalSeconds: 1),
            action: .none
        )
        engine.addTask(task)
        defer { engine.deleteTask(byId: task.id) }
        
        prefs.enableDndForOneHour()
        engine.onTick()
        engine.executeAction(for: task)
        
        let updated = engine.tasks.first { $0.id == task.id }
        XCTAssertEqual(updated?.effectiveTriggerCount ?? 0, 0)
    }
    
    func testSkipWhenScreenInactiveDefaultTrueAndPersistence() {
        let key = "ItsTime_Pref_SkipWhenScreenInactive"
        let defaults = UserDefaults.standard
        let hadKey = defaults.object(forKey: key) != nil
        let originalValue = defaults.bool(forKey: key)
        defer {
            if hadKey {
                defaults.set(originalValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
        
        defaults.removeObject(forKey: key)
        let freshPrefs = AppPreferences()
        XCTAssertTrue(freshPrefs.skipWhenScreenInactive, "屏幕未活跃时跳过提醒应默认开启")
        
        freshPrefs.skipWhenScreenInactive = false
        let reloadedPrefs = AppPreferences()
        XCTAssertFalse(reloadedPrefs.skipWhenScreenInactive, "关闭后应持久化保存")
    }
    
    func testScreenInactiveSkipsPreAlertWhenEnabled() {
        let prefs = AppPreferences.shared
        let originalSkip = prefs.skipWhenScreenInactive
        let originalPreAlert = prefs.audioPreAlertSeconds
        let originalDnd = prefs.dndUntil
        defer {
            prefs.skipWhenScreenInactive = originalSkip
            prefs.audioPreAlertSeconds = originalPreAlert
            prefs.dndUntil = originalDnd
            InterruptionGuard.isScreenInactiveOverride = nil
            AudioPreAlertHUD.shared.dismiss()
        }
        
        prefs.clearDnd()
        prefs.audioPreAlertSeconds = 5
        InterruptionGuard.isScreenInactiveOverride = { true }
        
        let engine = SchedulerEngine()
        let audioTask = ScheduleTask(
            name: "屏幕未活跃跳过测试",
            trigger: .countdown(totalSeconds: 300),
            action: .playLocalAudio(
                filePath: "Resources/Audio/眼保健操.mp3",
                displayName: "眼保健操",
                loop: false,
                volume: 0.8,
                durationSeconds: nil
            ),
            isEnabled: true
        )
        engine.addTask(audioTask)
        defer { engine.deleteTask(byId: audioTask.id) }
        
        // 1. 开启跳过：屏幕未活跃时应跳过预告，不弹出 pendingAudioAlert
        prefs.skipWhenScreenInactive = true
        engine.startAudioPreAlert(for: audioTask)
        XCTAssertNil(engine.pendingAudioAlert, "屏幕未活跃且开启跳过时，不应弹出音频预告")
        XCTAssertEqual(engine.tasks.first(where: { $0.id == audioTask.id })?.effectiveTriggerCount, 1)
        
        // 2. 关闭跳过：即使屏幕未活跃，也应正常弹出预告
        prefs.skipWhenScreenInactive = false
        engine.startAudioPreAlert(for: audioTask)
        XCTAssertNotNil(engine.pendingAudioAlert, "关闭跳过后，屏幕未活跃时仍应弹出音频预告")
        engine.skipAudioPreAlert()
    }
    
    func testFirstWeekdayDefaultMondayAndConfiguredCalendar() {
        let key = "ItsTime_Pref_FirstWeekday"
        let defaults = UserDefaults.standard
        let hadKey = defaults.object(forKey: key) != nil
        let originalValue = defaults.integer(forKey: key)
        defer {
            if hadKey {
                defaults.set(originalValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
        
        defaults.removeObject(forKey: key)
        let freshPrefs = AppPreferences()
        XCTAssertEqual(freshPrefs.firstWeekday, 2, "每周第一天应默认设为周一（2）")
        
        // 2026-11-30 是周一
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 11
        comps.day = 30
        comps.hour = 12
        let mondayDate = Calendar.current.date(from: comps)!
        
        var startOfWeekMon = Date()
        var intervalMon: TimeInterval = 0
        _ = freshPrefs.configuredCalendar.dateInterval(of: .weekOfYear, start: &startOfWeekMon, interval: &intervalMon, for: mondayDate)
        XCTAssertEqual(Calendar.current.component(.day, from: startOfWeekMon), 30, "周一为第一天时，2026-11-30 所在周应从 11/30 开始")
        
        freshPrefs.firstWeekday = 1
        let reloaded = AppPreferences()
        XCTAssertEqual(reloaded.firstWeekday, 1, "切换为周日后应持久化保存")
        
        var startOfWeekSun = Date()
        var intervalSun: TimeInterval = 0
        _ = reloaded.configuredCalendar.dateInterval(of: .weekOfYear, start: &startOfWeekSun, interval: &intervalSun, for: mondayDate)
        XCTAssertEqual(Calendar.current.component(.day, from: startOfWeekSun), 29, "周日为第一天时，2026-11-30 所在周应从 11/29 开始")
    }
}
