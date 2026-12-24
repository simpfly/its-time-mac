import SwiftUI
import AppKit

// MARK: - 原生 NSVisualEffectView 封装 (macOS 原生磨砂毛玻璃背景)
public struct GlassBackgroundView: NSViewRepresentable {
    public var material: NSVisualEffectView.Material = .underWindowBackground
    public var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    public var state: NSVisualEffectView.State = .active
    
    public init(
        material: NSVisualEffectView.Material = .underWindowBackground,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        state: NSVisualEffectView.State = .active
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.state = state
    }
    
    public func makeNSView(context: Context) -> NSVisualEffectView {
        let visualEffectView = NSVisualEffectView()
        visualEffectView.material = material
        visualEffectView.blendingMode = blendingMode
        visualEffectView.state = state
        return visualEffectView
    }
    
    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

// MARK: - 高透玻璃容器背景（可控透明度的原生毛玻璃 + 轻量 Tint，确保浅/深色下都能明显透出背景）
public struct TranslucentGlassBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    public init() {}

    public var body: some View {
        let isDark = colorScheme == .dark
        ZStack {
            GlassBackgroundView(
                material: .hudWindow,
                blendingMode: .behindWindow,
                state: .active
            )
            .opacity(isDark ? 0.90 : 0.85)

            // 极轻通透 Tint：主要由原生毛玻璃承担模糊与透光，避免纯色遮罩冲淡磨砂感
            LinearGradient(
                colors: isDark
                    ? [Color.black.opacity(0.12), Color.black.opacity(0.18)]
                    : [Color.white.opacity(0.10), Color.white.opacity(0.04)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

// MARK: - SwiftUI 原生 Glass 修饰符（通透磨砂 + 顶部高光折光 + 柔和景深）
public struct GlassCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    
    public var cornerRadius: CGFloat = 12
    public var isSpotlight: Bool = false
    public var isPaused: Bool = false
    public var isEnabled: Bool = true
    public var isHovered: Bool = false
    
    public func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let tintColor: Color = isSpotlight
            ? (isPaused ? Color.orange.opacity(isDark ? 0.14 : 0.06) : Color.accentColor.opacity(isDark ? 0.12 : 0.045))
            : Color.clear
        
        // 外层容器已提供原生毛玻璃模糊，卡片自身不再嵌套 Material 以避免多层发灰；
        // 深色模式采用微暗透明底 + 顶部微弱高光，浅色模式采用清澈半透明亮白渐变。
        let topSheen = isDark
            ? Color.white.opacity(isHovered ? 0.09 : (isEnabled ? 0.05 : 0.025))
            : Color.white.opacity(isHovered ? 0.52 : (isEnabled ? 0.42 : 0.24))
        let bottomSheen = isDark
            ? Color.black.opacity(0.08)
            : Color.white.opacity(isHovered ? 0.34 : (isEnabled ? 0.24 : 0.12))
        
        let topBorder = isDark
            ? Color.white.opacity(isHovered ? 0.24 : (isEnabled ? 0.15 : 0.08))
            : Color.white.opacity(isHovered ? 0.95 : (isEnabled ? 0.88 : 0.55))
        let bottomBorder = isDark
            ? Color.white.opacity(0.035)
            : Color.black.opacity(isEnabled ? 0.06 : 0.03)
        
        content
            .background(tintColor)
            .background(
                LinearGradient(
                    colors: [topSheen, bottomSheen],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [topBorder, bottomBorder],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
            )
            .shadow(
                color: Color.black.opacity(isDark ? (isSpotlight ? 0.28 : 0.18) : (isSpotlight ? 0.06 : 0.035)),
                radius: isSpotlight ? 10 : (isHovered ? 7 : 4),
                x: 0,
                y: isSpotlight ? 4 : (isHovered ? 3 : 1.5)
            )
    }
}

public extension View {
    func glassCard(cornerRadius: CGFloat = 12, isSpotlight: Bool = false, isPaused: Bool = false, isEnabled: Bool = true, isHovered: Bool = false) -> some View {
        self.modifier(GlassCardModifier(cornerRadius: cornerRadius, isSpotlight: isSpotlight, isPaused: isPaused, isEnabled: isEnabled, isHovered: isHovered))
    }
    
    // 兼容历史调用
    func glassCard(cornerRadius: CGFloat = 12, isHighlighted: Bool, isPaused: Bool = false) -> some View {
        self.modifier(GlassCardModifier(cornerRadius: cornerRadius, isSpotlight: isHighlighted, isPaused: isPaused, isEnabled: true))
    }
    
    func glassPanel(cornerRadius: CGFloat = 10) -> some View {
        self.modifier(TranslucentSubPanelModifier(cornerRadius: cornerRadius))
    }

    /// 悬浮玻璃面板外框（用于无边框 NSPanel：高透玻璃底 + 连续圆角 + 1px 渐变高光内描边）
    func translucentGlassContainer(cornerRadius: CGFloat = 16) -> some View {
        self.modifier(TranslucentGlassContainerModifier(cornerRadius: cornerRadius))
    }
    
    /// 统一桌面提醒浮窗 HUD 容器规范（毛玻璃材质、渐变描边、柔和投影）
    func glassHUD(cornerRadius: CGFloat = 16, accentColor: Color? = nil, drawsShadow: Bool = true) -> some View {
        self
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                (accentColor ?? Color.white).opacity(accentColor != nil ? 0.32 : 0.28),
                                Color.primary.opacity(0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
            )
            .shadow(color: Color.black.opacity(drawsShadow ? 0.18 : 0), radius: drawsShadow ? 20 : 0, x: 0, y: drawsShadow ? 10 : 0)
    }
    
    /// 轻量即时毛玻璃悬浮提示（替代系统原生延迟 .help）
    func floatingTooltip(_ text: String) -> some View {
        self.modifier(FloatingTooltipModifier(text: text))
    }
    
    /// 全局禁用 SwiftUI 焦点框及动效
    @ViewBuilder
    func disableFocusEffect() -> some View {
        if #available(macOS 14.0, *) {
            self.focusEffectDisabled()
        } else {
            self
        }
    }
}

// MARK: - 轻量即时毛玻璃悬浮提示控制器（独立无焦点浮层，不被 ScrollView 裁切）
@MainActor
private final class FloatingTooltipController {
    static let shared = FloatingTooltipController()
    
    private var panel: NSPanel?
    private var showWorkItem: DispatchWorkItem?
    private var activeId: UUID?
    
    func scheduleShow(id: UUID, text: String, delay: TimeInterval = 0.65) {
        guard !text.isEmpty else { return }
        showWorkItem?.cancel()
        activeId = id
        
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.activeId == id else { return }
            self.present(text: text)
        }
        showWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
    
    func hide(id: UUID) {
        guard activeId == id else { return }
        showWorkItem?.cancel()
        showWorkItem = nil
        activeId = nil
        panel?.orderOut(nil)
    }
    
    private func present(text: String) {
        let contentView = TooltipBubbleContent(text: text)
        let hosting = NSHostingView(rootView: contentView)
        hosting.layoutSubtreeIfNeeded()
        let fittingSize = hosting.fittingSize
        
        let panel = self.panel ?? {
            let p = NSPanel(
                contentRect: NSRect(origin: .zero, size: fittingSize),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .popUpMenu
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .transient]
            self.panel = p
            return p
        }()
        
        panel.contentView = hosting
        
        // 定位在鼠标指针上方居中（若靠近屏幕顶部则自动翻折到下方）
        let mouse = NSEvent.mouseLocation
        let screenFrame = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        
        var x = mouse.x - fittingSize.width / 2
        x = max(screenFrame.minX + 8, min(x, screenFrame.maxX - fittingSize.width - 8))
        
        var y = mouse.y + 18
        if y + fittingSize.height > screenFrame.maxY - 6 {
            y = mouse.y - fittingSize.height - 14
        }
        
        panel.setFrame(NSRect(x: x, y: y, width: fittingSize.width, height: fittingSize.height), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
    }
}

private struct TooltipBubbleContent: View {
    let text: String
    
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.primary)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: true, vertical: true)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.primary.opacity(0.12), lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.14), radius: 8, x: 0, y: 3)
            .padding(6) // 给阴影留出渲染空间，避免被浮窗边缘裁切
    }
}

private struct FloatingTooltipModifier: ViewModifier {
    let text: String
    @State private var tooltipId = UUID()
    
    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                if hovering {
                    FloatingTooltipController.shared.scheduleShow(id: tooltipId, text: text)
                } else {
                    FloatingTooltipController.shared.hide(id: tooltipId)
                }
            }
            .onDisappear {
                FloatingTooltipController.shared.hide(id: tooltipId)
            }
    }
}

private struct TranslucentSubPanelModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        content
            .background(
                LinearGradient(
                    colors: isDark
                        ? [Color.white.opacity(0.06), Color.black.opacity(0.08)]
                        : [Color.white.opacity(0.38), Color.white.opacity(0.22)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: isDark
                                ? [Color.white.opacity(0.16), Color.white.opacity(0.04)]
                                : [Color.white.opacity(0.85), Color.black.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
            )
    }
}

private struct TranslucentGlassContainerModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        content
            .background(TranslucentGlassBackground())
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: isDark
                                ? [Color.white.opacity(0.28), Color.white.opacity(0.10), Color.white.opacity(0.04)]
                                : [Color.white.opacity(0.92), Color.white.opacity(0.45), Color.black.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
            )
    }
}
