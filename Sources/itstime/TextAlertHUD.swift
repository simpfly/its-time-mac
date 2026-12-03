import SwiftUI
import AppKit

public struct TextAlertChecklistItem: Identifiable, Equatable {
    public let id: UUID
    public let text: String
    public var isCompleted: Bool

    public init(id: UUID = UUID(), text: String, isCompleted: Bool = false) {
        self.id = id
        self.text = text
        self.isCompleted = isCompleted
    }
}

public struct TextAlertChecklistResult: Equatable {
    public let header: String?
    public let items: [TextAlertChecklistItem]
}

public enum TextAlertChecklistParser {
    /// 解析多行文本中的清单项（支持 `1. ` / `2.` / `- ` 前缀）；若无清单行返回 nil
    public static func parse(_ text: String) -> TextAlertChecklistResult? {
        let lines = text.components(separatedBy: .newlines)
        var headerLines: [String] = []
        var items: [TextAlertChecklistItem] = []

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            if let itemText = extractChecklistItem(from: trimmed) {
                items.append(TextAlertChecklistItem(text: itemText))
            } else if items.isEmpty {
                headerLines.append(trimmed)
            } else {
                // 清单后面的普通行也归入清单项或忽略空行，保持简洁
                items.append(TextAlertChecklistItem(text: trimmed))
            }
        }

        guard !items.isEmpty else { return nil }
        let header = headerLines.isEmpty ? nil : headerLines.joined(separator: "\n")
        return TextAlertChecklistResult(header: header, items: items)
    }

    private static func extractChecklistItem(from line: String) -> String? {
        // 匹配 `- xxx` 或 `-xxx`
        if line.hasPrefix("-") {
            let rest = line.dropFirst().trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? nil : rest
        }

        // 匹配 `1. xxx` / `2.xxx` 等数字序号（排除 3.14 这类小数）
        if let dotIndex = line.firstIndex(of: "."), dotIndex > line.startIndex {
            let prefix = line[..<dotIndex]
            if prefix.allSatisfy(\.isNumber) {
                let afterDot = line.index(after: dotIndex)
                if afterDot < line.endIndex, line[afterDot].isNumber {
                    return nil
                }
                let rest = line[afterDot...].trimmingCharacters(in: .whitespaces)
                return rest.isEmpty ? nil : rest
            }
        }

        return nil
    }
}

@MainActor
public final class TextAlertHUD: ObservableObject {
    public static let shared = TextAlertHUD()
    fileprivate static let cardWidth: CGFloat = 296
    fileprivate static let cornerRadius: CGFloat = 16
    
    private struct QueuedAlert {
        let title: String
        let message: String
        let color: Color
        let onConfirm: () -> Void
        let onIgnore: () -> Void
    }
    private var queuedAlerts: [QueuedAlert] = []
    private var currentConfirmation: (() -> Void)?
    private var currentIgnoreAction: (() -> Void)?
    private var isDismissing = false
    private var alertWindow: NSPanel?
    @Published public var currentTitle: String = ""
    @Published public var currentMessage: String = ""
    @Published public var currentColor: Color = .accentColor
    @Published public var checklistHeader: String? = nil
    @Published public var checklistItems: [TextAlertChecklistItem] = []
    
    public init() {}
    
    /// 展示纯文本提醒弹窗卡片（在状态栏图标正下方微弹弹出，必须等待用户确认或忽略才关闭）
    public func show(
        title: String,
        message: String,
        color: Color = .accentColor,
        onConfirm: @escaping () -> Void = {},
        onIgnore: @escaping () -> Void = {}
    ) {
        if currentConfirmation != nil || currentIgnoreAction != nil || isDismissing {
            queuedAlerts.append(QueuedAlert(title: title, message: message, color: color, onConfirm: onConfirm, onIgnore: onIgnore))
            return
        }
        currentConfirmation = onConfirm
        currentIgnoreAction = onIgnore
        self.currentTitle = title.isEmpty ? "定时提醒" : title
        self.currentMessage = message.isEmpty ? "时间已到" : message
        self.currentColor = color

        let sourceForChecklist = message.isEmpty ? title : message
        if let parsed = TextAlertChecklistParser.parse(sourceForChecklist) {
            if let parsedHeader = parsed.header, !parsedHeader.isEmpty {
                self.checklistHeader = parsedHeader
            } else if !title.isEmpty && title != message && TextAlertChecklistParser.parse(title) == nil {
                self.checklistHeader = title
            } else {
                self.checklistHeader = nil
            }
            self.checklistItems = parsed.items
        } else {
            self.checklistHeader = nil
            self.checklistItems = []
        }
        
        if alertWindow == nil {
            createAlertWindow()
        }
        
        guard let window = alertWindow else { return }
        
        let targetFrame = calculateTargetFrame(window: window)
        
        if !window.isVisible {
            // 平滑入场起始位置：微向上偏移 4pt，透明度为 0（无过冲、零回弹弹跳）
            let initialFrame = NSRect(
                x: targetFrame.origin.x,
                y: targetFrame.origin.y + 4,
                width: targetFrame.width,
                height: targetFrame.height
            )
            
            window.setFrame(initialFrame, display: false)
            window.alphaValue = 0.0
            window.orderFrontRegardless()
            
            // 单阶段平滑微滑入与淡入（0.16s，纯净确定性动效）
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().alphaValue = 1.0
                window.animator().setFrame(targetFrame, display: true)
            }
        } else {
            // 已展示状态下若有内容更新，平滑过渡尺寸和位置
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().setFrame(targetFrame, display: true)
                window.animator().alphaValue = 1.0
            }
            window.orderFrontRegardless()
        }
        
        // 关键要求：绝不自动淡出！完全等待用户点击【我知道了/确认】才关闭！
    }
    
    private func calculateTargetFrame(window: NSPanel) -> NSRect {
        guard let hosting = window.contentViewController as? NSHostingController<TextAlertBubbleView> else {
            return NSRect(x: 0, y: 0, width: Self.cardWidth, height: 120)
        }
        
        // 强制重新计算并设定 SwiftUI 真实所需尺寸，杜绝高度测量滞后导致的向上偏移截断
        hosting.view.layoutSubtreeIfNeeded()
        let fittingSize = hosting.sizeThatFits(in: CGSize(width: Self.cardWidth, height: CGFloat.greatestFiniteMagnitude))
        let cardWidth = Self.cardWidth
        let cardHeight: CGFloat = max(110, fittingSize.height)
        
        let screen = StatusItemManager.shared.button?.window?.screen ?? NSScreen.main ?? NSScreen.screens[0]
        let screenRect = screen.visibleFrame
        
        // 状态栏下沿在屏幕坐标系中的 Y 坐标为 screenRect.maxY
        // 窗口顶部距离菜单栏底沿留出 10pt 呼吸间距
        let targetY = screenRect.maxY - cardHeight - 10
        
        // 水平精准居中于状态栏按钮
        var targetX: CGFloat
        if let statusButton = StatusItemManager.shared.button,
           let btnWindow = statusButton.window {
            let buttonRectInWindow = statusButton.convert(statusButton.bounds, to: nil)
            let buttonRectOnScreen = btnWindow.convertToScreen(buttonRectInWindow)
            targetX = buttonRectOnScreen.midX - cardWidth / 2
        } else {
            targetX = screenRect.maxX - cardWidth - 16
        }
        
        // 边界安全约束：防止超出屏幕左、右、顶
        targetX = max(screenRect.minX + 16, min(targetX, screenRect.maxX - cardWidth - 16))
        let finalY = min(targetY, screenRect.maxY - cardHeight - 8)
        
        return NSRect(x: targetX, y: finalY, width: cardWidth, height: cardHeight)
    }
    
    public func toggleChecklistItem(id: UUID) {
        if let idx = checklistItems.firstIndex(where: { $0.id == id }) {
            checklistItems[idx].isCompleted.toggle()
        }
    }

    /// 用户点击「好的」或「忽略」（轻微上收淡出）
    public func dismiss(ignored: Bool = false) {
        guard let window = alertWindow, window.isVisible, !isDismissing else { return }
        isDismissing = true
        window.makeFirstResponder(nil)
        let confirmation = currentConfirmation
        let ignoreAction = currentIgnoreAction
        currentConfirmation = nil
        currentIgnoreAction = nil
        if ignored {
            ignoreAction?()
        } else {
            confirmation?()
        }
        
        let exitFrame = NSRect(
            x: window.frame.origin.x,
            y: window.frame.origin.y + 4,
            width: window.frame.width,
            height: window.frame.height
        )
        
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            window.animator().alphaValue = 0.0
            window.animator().setFrame(exitFrame, display: true)
        }, completionHandler: {
            Task { @MainActor [weak self] in
                window.orderOut(nil)
                guard let self else { return }
                self.isDismissing = false
                if !self.queuedAlerts.isEmpty {
                    let next = self.queuedAlerts.removeFirst()
                    self.show(
                        title: next.title,
                        message: next.message,
                        color: next.color,
                        onConfirm: next.onConfirm,
                        onIgnore: next.onIgnore
                    )
                }
            }
        })
    }
    
    private func createAlertWindow() {
        let hosting = NSHostingController(rootView: TextAlertBubbleView())
        
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.cardWidth, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.contentViewController = hosting
        // Clip the native hosting surface too, so material backing cannot fill the corners.
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.view.layer?.cornerRadius = Self.cornerRadius
        hosting.view.layer?.cornerCurve = .continuous
        hosting.view.layer?.masksToBounds = true
        
        self.alertWindow = panel
    }
}

// MARK: - 文本提醒确认气泡卡片（支持纯文本与 1. / 2. / - 自动清单，必须等待用户确认才关闭）
struct TextAlertBubbleView: View {
    @ObservedObject var hud = TextAlertHUD.shared
    
    var body: some View {
        VStack(spacing: 10) {
            // 顶排靠左：与主程序一致的品牌图标 + It's Time（清单模式下右侧显示轻量完成计数）
            HStack {
                BrandTitleView()
                    .fixedSize()
                Spacer()
                if !hud.checklistItems.isEmpty {
                    let doneCount = hud.checklistItems.filter(\.isCompleted).count
                    Text("\(doneCount) / \(hud.checklistItems.count)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                }
            }
            
            // 第二排：清单模式或纯文本居中模式
            if !hud.checklistItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if let header = hud.checklistHeader, !header.isEmpty {
                        Text(header)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(hud.currentColor)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 2)
                    }
                    
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(hud.checklistItems) { item in
                                Button(action: {
                                    hud.toggleChecklistItem(id: item.id)
                                }) {
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 14))
                                            .foregroundColor(item.isCompleted ? hud.currentColor : .secondary.opacity(0.65))
                                            .padding(.top, 1)
                                        
                                        Text(item.text)
                                            .font(.system(size: 13))
                                            .foregroundColor(item.isCompleted ? .secondary : .primary)
                                            .strikethrough(item.isCompleted)
                                            .multilineTextAlignment(.leading)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color.primary.opacity(item.isCompleted ? 0.02 : 0.05))
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 240)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
            } else {
                VStack(spacing: 4) {
                    Text(hud.currentTitle)
                        .font(.system(size: hud.currentTitle.count > 25 ? 14 : (hud.currentTitle.count > 14 ? 16 : 18), weight: .regular))
                        .foregroundColor(hud.currentColor)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .frame(maxWidth: .infinity)
                        .fixedSize(horizontal: false, vertical: true)
                    
                    // 若有不同的附加详情内容，在下方轻量展示
                    if !hud.currentMessage.isEmpty && hud.currentMessage != hud.currentTitle && hud.currentMessage != "时间已到" {
                        Text(hud.currentMessage)
                            .font(.system(size: 11, weight: .regular))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
            }
            
            // 底部操作区：左侧【忽略】，右侧【好的】
            HStack(spacing: 10) {
                Button(action: {
                    hud.dismiss(ignored: true)
                }) {
                    Text("忽略")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.07))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(Color.primary.opacity(0.12), lineWidth: 0.6)
                        )
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                
                Button(action: {
                    hud.dismiss(ignored: false)
                }) {
                    Text("好的")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 6)
                        .background(hud.currentColor)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(16)
        .frame(width: TextAlertHUD.cardWidth)
        .glassHUD(cornerRadius: TextAlertHUD.cornerRadius, accentColor: hud.currentColor, drawsShadow: false)
    }
}
