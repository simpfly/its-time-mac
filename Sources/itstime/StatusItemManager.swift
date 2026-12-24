import AppKit
import SwiftUI
import Combine

@MainActor
public final class StatusItemManager: NSObject, NSMenuDelegate, ObservableObject {
    public static let shared = StatusItemManager()
    
    @Published private(set) var quickReminderRequest = 0

    private var statusItem: NSStatusItem!
    private var mainPanel: MenuBarFloatingPanel!
    private var quickReminderPopover: NSPopover?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var cancellables = Set<AnyCancellable>()

    private var isMainPanelShown: Bool {
        mainPanel?.isVisible == true
    }
    
    public var button: NSStatusBarButton? {
        statusItem?.button
    }
    
    public override init() {
        super.init()
    }
    
    public func setup() {
        // 创建系统状态栏项
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        
        // 创建左键展开的无边框透明悬浮面板（替代原生 NSPopover，消除厚重背板）
        let panel = MenuBarFloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 540),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace]
        panel.onRequestClose = { [weak self] in
            self?.closePopover()
        }

        let hostingController = NSHostingController(rootView: MenuBarView())
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentViewController = hostingController
        self.mainPanel = panel

        // 应用失去焦点时自动收起面板（若正在展示 sheet 则保持）
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isMainPanelShown, self.mainPanel.attachedSheet == nil else { return }
                self.closePopover()
            }
        }
        
        // 绑定状态变化监听，实时更新状态栏图标与文字
        bindUpdates()
        
        // 初始化外观
        updateStatusItemAppearance()
    }
    
    private func bindUpdates() {
        SchedulerEngine.shared.$activeCountdownSummary
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItemAppearance()
            }
            .store(in: &cancellables)
        
        SchedulerEngine.shared.$pendingAudioAlert
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItemAppearance()
            }
            .store(in: &cancellables)
        
        AudioService.shared.$isPlaying
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItemAppearance()
            }
            .store(in: &cancellables)
        
        AudioService.shared.$formattedRemainingTime
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItemAppearance()
            }
            .store(in: &cancellables)
        
        AppPreferences.shared.$dndUntil
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusItemAppearance()
            }
            .store(in: &cancellables)
    }
    
    /// 动态刷新状态栏图标和文字
    private func updateStatusItemAppearance() {
        guard let button = statusItem?.button else { return }
        
        // 当面板正在展开展示时，保持 statusItem 布局与宽度绝对静止，
        // 严禁在展开期间变更 button 文本导致宽度伸缩，从而引起弹窗窗口横向位移/跳动！
        if isMainPanelShown || quickReminderPopover?.isShown == true {
            return
        }
        
        if AppPreferences.shared.isDndActive {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
                .applying(.init(paletteColors: [.systemOrange]))
            button.image = NSImage(systemSymbolName: "moon.zzz.fill", accessibilityDescription: "免打扰中")?
                .withSymbolConfiguration(config)
            button.imagePosition = .imageLeft
            button.attributedTitle = NSAttributedString(string: "")
        } else if let preAlert = SchedulerEngine.shared.pendingAudioAlert {
            let isLink: Bool = {
                if case .openURL = preAlert.task.action { return true }
                return false
            }()
            let tintColor: NSColor = isLink ? .systemBlue : .systemOrange
            let symbolName = isLink ? "safari.fill" : "bell.badge.waveform.fill"
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .bold)
                .applying(.init(paletteColors: [tintColor]))
            button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "预告倒计时")?
                .withSymbolConfiguration(config)
            button.imagePosition = .imageLeft
            
            let attr = NSAttributedString(
                string: " \(preAlert.seconds)s",
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold),
                    .foregroundColor: tintColor
                ]
            )
            button.attributedTitle = attr
        } else if AudioService.shared.isPlaying {
            // 音频正在播放中：显示波形图标 + 实时剩余时间
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .bold)
                .applying(.init(paletteColors: [.systemGreen]))
            let image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "正在播放音频")?
                .withSymbolConfiguration(config)
            button.image = image
            button.imagePosition = .imageLeft
            
            let remText = AudioService.shared.formattedRemainingTime
            let titleStr = remText.isEmpty ? "" : " \(remText)"
            let attr = NSAttributedString(
                string: titleStr,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold),
                    .foregroundColor: NSColor.systemGreen
                ]
            )
            button.attributedTitle = attr
        } else {
            button.image = BrandIcon.menuBar
            button.imagePosition = .imageLeft
            
            if let summary = SchedulerEngine.shared.activeCountdownSummary {
                let attr = NSAttributedString(
                    string: " \(summary)",
                    attributes: [
                        .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                        .foregroundColor: NSColor.labelColor
                    ]
                )
                button.attributedTitle = attr
            } else {
                button.attributedTitle = NSAttributedString(string: "")
            }
        }
    }
    
    /// 状态栏点击响应（分发左键与右键）
    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else { return }
        
        let isRightClick = event.type == .rightMouseUp ||
                           (event.type == .leftMouseUp && event.modifierFlags.contains(.control))
        
        if isRightClick {
            // 右键唤起快捷上下文菜单
            showContextMenu()
        } else {
            // 左键切换主面板展开/关闭
            togglePopover()
        }
    }
    
    /// 展开主面板展示
    public func openPopover() {
        quickReminderPopover?.performClose(nil)
        guard let button = statusItem.button, let panel = mainPanel else { return }
        if !panel.isVisible {
            positionMainPanel(relativeTo: button)
            NSApplication.shared.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            installDismissMonitors()
        }
    }
    
    /// 所有新建提醒入口复用菜单栏中的快捷设置面板。
    public func openQuickReminder() {
        guard let button = statusItem?.button else { return }
        if isMainPanelShown { closePopover() }
        if quickReminderPopover == nil {
            let panel = NSPopover()
            panel.behavior = .transient
            panel.animates = false
            panel.delegate = self
            panel.contentViewController = NSHostingController(rootView: QuickReminderPopoverView())
            panel.setValue(true, forKeyPath: "shouldHideAnchor")
            quickReminderPopover = panel
        }
        guard let panel = quickReminderPopover else { return }
        NSApplication.shared.activate(ignoringOtherApps: true)
        if !panel.isShown {
            panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        panel.contentViewController?.view.window?.makeKey()
        quickReminderRequest += 1
    }

    /// 切换左键主面板展示
    public func togglePopover() {
        quickReminderPopover?.performClose(nil)
        if isMainPanelShown {
            closePopover()
        } else {
            openPopover()
        }
    }
    
    /// 关闭主面板
    public func closePopover() {
        quickReminderPopover?.performClose(nil)
        removeDismissMonitors()
        if let panel = mainPanel, panel.isVisible {
            panel.makeFirstResponder(nil)
            panel.orderOut(nil)
            updateStatusItemAppearance()
        }
    }
    
    /// 弹出右键快捷菜单
    public func showContextMenu() {
        closePopover()
        
        let menu = buildContextMenu()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    private func positionMainPanel(relativeTo button: NSStatusBarButton) {
        guard let panel = mainPanel,
              let buttonWindow = button.window else { return }
        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonRectOnScreen = buttonWindow.convertToScreen(buttonRectInWindow)

        let screen = NSScreen.screens.first(where: { $0.frame.intersects(buttonRectOnScreen) }) ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let panelSize = panel.frame.size

        var x = buttonRectOnScreen.midX - panelSize.width / 2
        x = max(visibleFrame.minX + 8, min(x, visibleFrame.maxX - panelSize.width - 8))

        let y = max(visibleFrame.minY + 8, buttonRectOnScreen.minY - panelSize.height - 6)
        panel.setFrame(NSRect(x: x, y: y, width: panelSize.width, height: panelSize.height), display: true)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isMainPanelShown, self.mainPanel.attachedSheet == nil else { return }
                self.closePopover()
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, self.isMainPanelShown, self.mainPanel.attachedSheet == nil else { return event }
            let targetWindow = event.window
            let isInsideMainPanel = targetWindow == self.mainPanel || targetWindow?.parent == self.mainPanel
            let isStatusButtonWindow = targetWindow == self.statusItem.button?.window
            if !isInsideMainPanel && !isStatusButtonWindow {
                self.closePopover()
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
    }
    
    // MARK: - NSMenuDelegate
    public func menuDidClose(_ menu: NSMenu) {
        // 菜单关闭后，及时解绑 statusItem.menu，恢复常规左键点击分发
        statusItem.menu = nil
    }
    
    // MARK: - 构建右键快捷菜单
    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu(title: "ItsTimeContextMenu")
        let newReminderItem = NSMenuItem(
            title: "新建提醒…",
            action: #selector(openNewReminder),
            keyEquivalent: "n"
        )
        newReminderItem.target = self
        newReminderItem.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
        menu.addItem(newReminderItem)
        menu.addItem(NSMenuItem.separator())
        
        // 1. 打开独立主窗口
        let mainWindowItem = NSMenuItem(
            title: "打开主窗口",
            action: #selector(openMainWindow),
            keyEquivalent: "o"
        )
        mainWindowItem.target = self
        mainWindowItem.image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
        menu.addItem(mainWindowItem)
        
        // 2. 日历与提醒事项
        let calendarItem = NSMenuItem(
            title: "日历与提醒事项",
            action: #selector(openCalendarSync),
            keyEquivalent: "c"
        )
        calendarItem.target = self
        calendarItem.image = NSImage(systemSymbolName: "calendar.badge.clock", accessibilityDescription: nil)
        menu.addItem(calendarItem)
        
        // 3. 屏幕时间与事件统计
        let screenTimeItem = NSMenuItem(
            title: "屏幕时间与事件统计",
            action: #selector(openScreenTime),
            keyEquivalent: "s"
        )
        screenTimeItem.target = self
        screenTimeItem.image = NSImage(systemSymbolName: "hourglass", accessibilityDescription: nil)
        menu.addItem(screenTimeItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // 3. 一键暂停 / 恢复所有任务
        let hasActive = SchedulerEngine.shared.hasActiveRunningTasks
        let pauseAllItem = NSMenuItem(
            title: hasActive ? "暂停所有任务" : "恢复所有任务",
            action: #selector(togglePauseAllTasks),
            keyEquivalent: "p"
        )
        pauseAllItem.target = self
        pauseAllItem.image = NSImage(
            systemSymbolName: hasActive ? "pause.circle" : "play.circle",
            accessibilityDescription: nil
        )
        menu.addItem(pauseAllItem)
        
        // 3.5 临时免打扰
        if AppPreferences.shared.isDndActive {
            let rem = AppPreferences.shared.dndRemainingDescription ?? ""
            let resumeDndItem = NSMenuItem(
                title: "结束免打扰\(rem.isEmpty ? "" : " (剩\(rem))")",
                action: #selector(clearDndAction),
                keyEquivalent: ""
            )
            resumeDndItem.target = self
            resumeDndItem.image = NSImage(systemSymbolName: "bell.badge", accessibilityDescription: nil)
            menu.addItem(resumeDndItem)
        } else {
            let dndMenu = NSMenu()
            let oneHourItem = NSMenuItem(title: "暂停提醒 1 小时", action: #selector(enableDndOneHourAction), keyEquivalent: "")
            oneHourItem.target = self
            dndMenu.addItem(oneHourItem)
            
            let todayItem = NSMenuItem(title: "今日不再提醒", action: #selector(enableDndTodayAction), keyEquivalent: "")
            todayItem.target = self
            dndMenu.addItem(todayItem)
            
            let dndRootItem = NSMenuItem(title: "临时免打扰", action: nil, keyEquivalent: "")
            dndRootItem.image = NSImage(systemSymbolName: "moon.zzz", accessibilityDescription: nil)
            dndRootItem.submenu = dndMenu
            menu.addItem(dndRootItem)
        }
        
        // 4. 正在播放音频时提供一键停止
        if AudioService.shared.isPlaying {
            let playingName = AudioService.shared.currentPlayingName
            let stopAudioItem = NSMenuItem(
                title: "停止播放: \(playingName)",
                action: #selector(stopAudio),
                keyEquivalent: "."
            )
            stopAudioItem.target = self
            stopAudioItem.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: nil)
            menu.addItem(stopAudioItem)
        }
        
        menu.addItem(NSMenuItem.separator())
        
        // 5. 偏好设置
        let prefItem = NSMenuItem(
            title: "偏好设置...",
            action: #selector(openPreferences),
            keyEquivalent: ","
        )
        prefItem.target = self
        prefItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(prefItem)
        
        // 6. 关于 It's Time
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let aboutItem = NSMenuItem(
            title: "关于 It's Time (v\(appVersion))",
            action: #selector(showAbout),
            keyEquivalent: ""
        )
        aboutItem.target = self
        aboutItem.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)
        menu.addItem(aboutItem)
        
        menu.addItem(NSMenuItem.separator())
        
        // 8. 退出 It's Time
        let quitItem = NSMenuItem(
            title: "退出 It's Time",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        quitItem.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        menu.addItem(quitItem)
        
        return menu
    }
    
    // MARK: - 菜单 Action 响应
    @objc private func openNewReminder() {
        WindowManager.shared.openNewReminder()
    }

    @objc private func openScreenTime() {
        closePopover()
        WindowManager.shared.openMainWindow()
        NotificationCenter.default.post(name: NSNotification.Name("ItsTime_ShowScreenTimePage"), object: nil)
    }
    
    @objc private func openCalendarSync() {
        closePopover()
        WindowManager.shared.openCalendarSyncWindow()
    }
    
    @objc private func showAbout() {
        WindowManager.shared.openAboutWindow()
    }
    
    @objc private func openMainWindow() {
        closePopover()
        WindowManager.shared.openMainWindow()
    }
    
    @objc private func togglePauseAllTasks() {
        SchedulerEngine.shared.togglePauseAll()
    }
    
    @objc private func enableDndOneHourAction() {
        SchedulerEngine.shared.enableDndForOneHour()
    }
    
    @objc private func enableDndTodayAction() {
        SchedulerEngine.shared.enableDndUntilTomorrow()
    }
    
    @objc private func clearDndAction() {
        SchedulerEngine.shared.clearDnd()
    }
    
    @objc private func openPreferences() {
        closePopover()
        WindowManager.shared.openPreferencesWindow()
    }
    
    @objc private func stopAudio() {
        AudioService.shared.stop(fadeOut: true)
    }
    
    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}

// MARK: - 自定义无边框透明悬浮面板（可聚焦输入，支持 Esc 关闭）
private final class MenuBarFloatingPanel: NSPanel {
    var onRequestClose: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        guard attachedSheet == nil else {
            super.cancelOperation(sender)
            return
        }
        onRequestClose?()
    }
}

// MARK: - NSPopoverDelegate
extension StatusItemManager: NSPopoverDelegate {
    public func popoverWillClose(_ notification: Notification) {
        // 关闭前清空 firstResponder，避免 SwiftUI KeyViewProxy 持有已释放视图的 unowned 引用导致崩溃
        if let closedPopover = notification.object as? NSPopover {
            closedPopover.contentViewController?.view.window?.makeFirstResponder(nil)
        } else {
            quickReminderPopover?.contentViewController?.view.window?.makeFirstResponder(nil)
        }
    }

    public func popoverDidClose(_ notification: Notification) {
        // 弹窗关闭后，立即刷新状态栏文字与图标，恢复实时更新
        updateStatusItemAppearance()
    }
}
