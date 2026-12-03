import SwiftUI
import AppKit

// MARK: - 计划视图模式切换按钮
struct PlannedViewModeToggleButton: View {
    @ObservedObject var prefs = AppPreferences.shared
    @State private var isHovered: Bool = false
    
    private var isAgendaMode: Bool {
        prefs.plannedTasksViewMode == .agendaList
    }
    
    var body: some View {
        Button(action: {
            prefs.plannedTasksViewMode = isAgendaMode ? .card : .agendaList
        }) {
            Image(systemName: isAgendaMode ? "rectangle.grid.1x2" : "list.bullet")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(isHovered ? .primary : .secondary)
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered ? Color.primary.opacity(0.08) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { isHovered = $0 }
        .floatingTooltip(isAgendaMode ? "切换为卡片视图" : "切换为紧凑列表视图")
        .accessibilityLabel(isAgendaMode ? "切换为卡片视图" : "切换为紧凑列表视图")
    }
}

// MARK: - 极简紧凑日程列表行
struct PlannedAgendaRowView: View {
    let task: ScheduleTask
    let isNextUp: Bool
    let onToggleEnabled: () -> Void
    let onExecuteNow: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onSyncToCalendar: () -> Void
    let onSyncToReminders: () -> Void
    
    @State private var isHovered: Bool = false
    
    var body: some View {
        HStack(spacing: 10) {
            // 1. 左侧时间（等宽数字）
            Text(displayTimeText)
                .font(.system(size: 13, weight: isNextUp ? .semibold : .medium, design: .rounded))
                .monospacedDigit()
                .foregroundColor(timeColor)
                .frame(width: 46, alignment: .leading)
                .lineLimit(1)
            
            // 2. 图标方框
            Group {
                if case .openURL(let urlString) = task.action {
                    FaviconIconView(urlString: urlString, fallbackSystemName: resolvedIconName, size: 14, fallbackColor: iconForegroundColor)
                } else {
                    Image(systemName: resolvedIconName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(iconForegroundColor)
                }
            }
            .frame(width: 26, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(iconBackgroundColor)
            )
            
            // 3. 任务标题
            Text(task.name)
                .font(.system(size: 13.5, weight: isNextUp ? .semibold : .medium))
                .foregroundColor(task.isEnabled ? .primary : .secondary.opacity(0.6))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            // 4. 右侧动作胶囊标签
            Text(actionPillText)
                .font(.system(size: 11, weight: isNextUp ? .medium : .regular))
                .foregroundColor(pillForegroundColor)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(pillBackgroundColor)
                .clipShape(Capsule())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(rowBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(borderColor, lineWidth: isNextUp ? 1.1 : 0.7)
        )
        .opacity(task.isEnabled ? 1.0 : 0.65)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) { onEdit() }
        .contextMenu {
            Button("测试运行") { onExecuteNow() }
            Button(task.isEnabled ? "停用" : "启用") { onToggleEnabled() }
            Divider()
            Button("添加到日历") { onSyncToCalendar() }
            Button("添加到提醒事项") { onSyncToReminders() }
            Divider()
            Button("编辑...") { onEdit() }
            Button("删除", role: .destructive) { onDelete() }
        }
    }
    
    // MARK: - 视觉样式计算
    
    private var rowBackground: Color {
        if isNextUp {
            return Color(nsColor: .controlBackgroundColor).opacity(isHovered ? 0.98 : 0.9)
        }
        return Color(nsColor: .controlBackgroundColor).opacity(isHovered ? 0.82 : 0.62)
    }
    
    private var borderColor: Color {
        if isNextUp {
            return Color.accentColor.opacity(0.45)
        }
        return isHovered ? Color.primary.opacity(0.14) : Color.primary.opacity(0.06)
    }
    
    private var timeColor: Color {
        if !task.isEnabled { return .secondary.opacity(0.55) }
        return isNextUp ? .accentColor : .secondary
    }
    
    private var iconForegroundColor: Color {
        if !task.isEnabled { return .secondary.opacity(0.55) }
        return isNextUp ? .accentColor : .secondary
    }
    
    private var iconBackgroundColor: Color {
        if isNextUp {
            return Color.accentColor.opacity(0.14)
        }
        return Color.primary.opacity(0.05)
    }
    
    private var pillForegroundColor: Color {
        if !task.isEnabled { return .secondary.opacity(0.6) }
        return isNextUp ? .accentColor : .secondary
    }
    
    private var pillBackgroundColor: Color {
        if isNextUp {
            return Color.accentColor.opacity(0.12)
        }
        return Color.primary.opacity(0.05)
    }
    
    // MARK: - 数据格式化
    
    private var displayTimeText: String {
        if task.isEnabled, !task.isPaused, let next = task.calculateNextTriggerDate(from: Date()) {
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            return formatter.string(from: next)
        }
        switch task.trigger {
        case .daily(let hour, let minute), .weekly(_, let hour, let minute):
            return String(format: "%02d:%02d", hour, minute)
        case .once(let date):
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            return formatter.string(from: date)
        case .interval(let secs):
            if secs < 60 { return "\(secs)s" }
            let m = secs / 60
            return m >= 60 && m % 60 == 0 ? "\(m / 60)h" : "\(m)m"
        case .countdown(let total):
            let m = (task.countdownRemainingSeconds ?? total) / 60
            return "\(m)m"
        }
    }
    
    private var resolvedIconName: String {
        let lower = task.name.lowercased()
        if lower.contains("眼") || lower.contains("远眺") || lower.contains("视") {
            return "eye"
        }
        if lower.contains("喝水") || lower.contains("饮水") || lower.contains("水") {
            return "drop"
        }
        if lower.contains("八段锦") || lower.contains("站") || lower.contains("活动") || lower.contains("运动") || lower.contains("拉伸") {
            return "figure.stand"
        }
        if lower.contains("太阳") || lower.contains("窗外") || lower.contains("户外") {
            return "sun.max"
        }
        switch task.action {
        case .none:
            return task.effectiveVoiceAnnouncementEnabled ? "waveform" : "bell"
        case .popupContent(let mode):
            switch mode {
            case .textNotification: return "text.bubble"
            case .customChecklist: return "checklist"
            case .todaySystemAgenda: return "calendar.day.timeline.left"
            }
        case .playLocalAudio:
            return "waveform"
        case .openURL:
            return "safari"
        }
    }
    
    private var actionPillText: String {
        if !task.isEnabled { return "已停用" }
        if task.isPaused { return "已暂停" }
        
        switch task.action {
        case .none:
            return task.effectiveVoiceAnnouncementEnabled ? "语音提醒" : "轻柔提示音"
        case .popupContent(let mode):
            switch mode {
            case .textNotification: return "文本提示"
            case .customChecklist(let items): return "清单 · \(items.count)项"
            case .todaySystemAgenda: return "今日日程"
            }
        case .playLocalAudio(let path, let name, _, _, let durationSeconds):
            let base = name.isEmpty ? ((path as NSString).lastPathComponent as NSString).deletingPathExtension : name
            let label = base.isEmpty ? "完整音频" : base
            if let duration = durationSeconds, duration > 0 {
                if duration >= 60 {
                    return "\(label) · \(duration / 60)m"
                } else {
                    return "\(label) · \(duration)s"
                }
            }
            return label
        case .openURL(let urlString):
            if let title = task.urlTitle, !title.isEmpty {
                return title
            }
            let host = URL(string: urlString)?.host ?? urlString
            return host.replacingOccurrences(of: "www.", with: "")
        }
    }
}

// MARK: - 共享计划区域（包含标题、切换按钮与双视图渲染）
struct PlannedTasksSectionView<CardContent: View>: View {
    let tasks: [ScheduleTask]
    let onToggleEnabled: (ScheduleTask) -> Void
    let onExecuteNow: (ScheduleTask) -> Void
    let onEdit: (ScheduleTask) -> Void
    let onDelete: (ScheduleTask) -> Void
    let onSyncToCalendar: (ScheduleTask) -> Void
    let onSyncToReminders: (ScheduleTask) -> Void
    @ViewBuilder let cardBuilder: (ScheduleTask) -> CardContent
    
    @ObservedObject private var prefs = AppPreferences.shared
    
    /// 列表中最近即将触发的第一条已启用且未暂停的任务 ID
    private var nextUpTaskId: UUID? {
        let now = Date()
        return tasks.first { task in
            task.isEnabled && !task.isPaused && task.calculateNextTriggerDate(from: now) != nil
        }?.id
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeaderView(
                icon: "list.bullet.rectangle",
                title: "计划",
                count: tasks.count,
                accentColor: .secondary
            ) {
                PlannedViewModeToggleButton()
            }
            
            LazyVStack(spacing: 8) {
                ForEach(tasks) { task in
                    if prefs.plannedTasksViewMode == .agendaList {
                        PlannedAgendaRowView(
                            task: task,
                            isNextUp: task.id == nextUpTaskId,
                            onToggleEnabled: { onToggleEnabled(task) },
                            onExecuteNow: { onExecuteNow(task) },
                            onEdit: { onEdit(task) },
                            onDelete: { onDelete(task) },
                            onSyncToCalendar: { onSyncToCalendar(task) },
                            onSyncToReminders: { onSyncToReminders(task) }
                        )
                    } else {
                        cardBuilder(task)
                    }
                }
            }
        }
    }
}
