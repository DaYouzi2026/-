import SwiftUI

/// 提词框的位置与大小。全部用相对屏幕的比例存，换机型、横竖屏都不会跑偏。
struct BoxLayout: Equatable {
    var x: CGFloat
    var y: CGFloat
    var w: CGFloat
    var h: CGFloat

    /// 中等框：宽度占 86%，高度约四分之一屏
    static let standard = BoxLayout(x: 0.07, y: 0.12, w: 0.86, h: 0.295)

    static let minW: CGFloat = 0.40
    static let minH: CGFloat = 0.13
    static let maxW: CGFloat = 0.96
    static let maxH: CGFloat = 0.62
    /// 框的最高位置：以前卡在 0.05，顶部那段空间一直用不上，眼神被迫往下。
    /// 放到 0.02，能贴到顶部栏下面（再上把手会被顶出画面）。
    static let minY: CGFloat = 0.02
    /// 框的最大下沿，给底部工具栏让位（竖屏）
    static let maxBottom: CGFloat = 0.68
    /// 横屏时底部工具栏占的比例更大（屏幕本来就矮），下沿要再收一点
    static let maxBottomLand: CGFloat = 0.58

    func rect(in size: CGSize) -> CGRect {
        CGRect(x: x * size.width,
               y: y * size.height,
               width: w * size.width,
               height: h * size.height)
    }

    func clamped(maxBottom: CGFloat = BoxLayout.maxBottom) -> BoxLayout {
        var l = self
        l.w = min(max(l.w, BoxLayout.minW), BoxLayout.maxW)
        l.h = min(max(l.h, BoxLayout.minH), BoxLayout.maxH)
        l.x = min(max(l.x, 0.02), 0.98 - l.w)
        l.y = min(max(l.y, BoxLayout.minY), max(BoxLayout.minY, maxBottom - l.h))
        return l
    }
}

/// 三档预设 + 满屏，点一下直接换
enum BoxPreset: String, CaseIterable, Identifiable {
    case small, medium, large, full

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "小"
        case .medium: return "中"
        case .large: return "大"
        case .full: return "满屏"
        }
    }

    /// 竖屏沿用原来那套比例；横屏是一条横向长条，铺在画面上半部 ——
    /// 横着拍时字本来就是一整行一整行地念，框越宽越不用左右找。
    func layout(landscape: Bool) -> BoxLayout {
        if landscape {
            switch self {
            case .small:  return BoxLayout(x: 0.12, y: 0.10, w: 0.70, h: 0.22)
            case .medium: return BoxLayout(x: 0.04, y: 0.09, w: 0.92, h: 0.30)
            case .large:  return BoxLayout(x: 0.03, y: 0.07, w: 0.94, h: 0.40)
            case .full:   return BoxLayout(x: 0.02, y: 0.05, w: 0.96, h: 0.50)
            }
        }
        switch self {
        case .small:  return BoxLayout(x: 0.14, y: 0.14, w: 0.72, h: 0.20)
        case .medium: return .standard
        case .large:  return BoxLayout(x: 0.05, y: 0.09, w: 0.90, h: 0.38)
        case .full:   return BoxLayout(x: 0.02, y: 0.05, w: 0.96, h: 0.58)
        }
    }

    /// 当前布局离哪一档最近（用来高亮选中态）
    static func nearest(_ l: BoxLayout, landscape: Bool = false) -> BoxPreset? {
        for p in BoxPreset.allCases {
            let base = p.layout(landscape: landscape)
            if abs(base.h - l.h) < 0.03 && abs(base.w - l.w) < 0.04 {
                return p
            }
        }
        return nil
    }
}

/// 朗读行在框内的位置档：偏上 / 居中 / 偏下
enum FocusPreset: String, CaseIterable, Identifiable {
    case upper, center, lower

    var id: String { rawValue }

    var title: String {
        switch self {
        case .upper:  return "偏上"
        case .center: return "居中"
        case .lower:  return "偏下"
        }
    }

    var value: CGFloat {
        switch self {
        case .upper:  return 0.28
        case .center: return 0.50
        case .lower:  return 0.68
        }
    }

    static func nearest(_ v: CGFloat) -> FocusPreset {
        allCases.min { abs($0.value - v) < abs($1.value - v) } ?? .center
    }
}

/// 悬浮提词框：拖动顶部把手移动，右下角手柄改大小
struct PrompterBox<Content: View>: View {
    @Binding var layout: BoxLayout
    let canvas: CGSize
    var bordered: Bool
    var focusLine: Bool
    /// 朗读行在框内的高度比例（和 ScriptTextView 用同一个值，焦点线才和停住的那行重合）
    var readPos: CGFloat = ScriptTextView.defaultFocus
    /// 框最多能拖到屏幕多低（横屏要更靠上，给底部工具栏留地方）
    var maxBottom: CGFloat = BoxLayout.maxBottom
    var onCommit: (BoxLayout) -> Void
    let content: (CGSize) -> Content

    @State private var moveBase: BoxLayout?
    @State private var sizeBase: BoxLayout?
    /// 拖动期间的本地副本，避免每帧回写父视图把相机预览也一起重算
    @State private var live: BoxLayout?

    private let radius: CGFloat = 22

    /// 父视图改了布局（比如点预设），丢弃本地副本
    private var shown: BoxLayout { live ?? layout }

    init(layout: Binding<BoxLayout>,
         canvas: CGSize,
         bordered: Bool = true,
         focusLine: Bool = true,
         readPos: CGFloat = ScriptTextView.defaultFocus,
         maxBottom: CGFloat = BoxLayout.maxBottom,
         onCommit: @escaping (BoxLayout) -> Void = { _ in },
         @ViewBuilder content: @escaping (CGSize) -> Content) {
        self._layout = layout
        self.canvas = canvas
        self.bordered = bordered
        self.focusLine = focusLine
        self.readPos = readPos
        self.maxBottom = maxBottom
        self.onCommit = onCommit
        self.content = content
    }

    var body: some View {
        let r = shown.rect(in: canvas)

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(bordered ? Color.black.opacity(0.30) : Color.clear)

            content(CGSize(width: r.width, height: r.height))
                .frame(width: r.width, height: r.height)
                // 上下边缘渐隐，别让字被硬生生切掉
                .mask(
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .white, location: 0.08),
                        .init(color: .white, location: 0.90),
                        .init(color: .clear, location: 1.0)
                    ], startPoint: .top, endPoint: .bottom)
                )

            if focusLine {
                Rectangle()
                    .fill(
                        LinearGradient(colors: [Color.white.opacity(0.0),
                                                Color.white.opacity(0.18),
                                                Color.white.opacity(0.0)],
                                       startPoint: .leading,
                                       endPoint: .trailing)
                    )
                    .frame(width: max(0, r.width - 28), height: 1)
                    .offset(x: 14, y: r.height * readPos)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: r.width, height: r.height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(Color.white.opacity(bordered ? 0.20 : 0.0), lineWidth: 1)
        )
        .overlay(alignment: .top) { grip }
        .overlay(alignment: .bottomTrailing) { knob }
        .shadow(color: Color.black.opacity(bordered ? 0.28 : 0), radius: 16, x: 0, y: 8)
        .position(x: r.midX, y: r.midY)
        .onChange(of: layout) { _ in live = nil }
    }

    // MARK: 把手

    private var grip: some View {
        // 整条上沿都能抓：以前只有中间 100pt 宽的小胶囊能拖，
        // 手指偏一点就没反应，看起来像「拉不上去」。现在整条上沿 30pt 高都是把手。
        Capsule()
            .fill(Color.white.opacity(bordered ? 0.62 : 0.34))
            .frame(width: 44, height: 5)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .contentShape(Rectangle())
            .offset(y: -24)
            .gesture(moveGesture)
    }

    // MARK: 缩放手柄

    private var knob: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(bordered ? 0.18 : 0.10))
            Circle()
                .stroke(Color.white.opacity(bordered ? 0.50 : 0.28), lineWidth: 1)
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(Color.white.opacity(bordered ? 0.88 : 0.55))
        }
        .frame(width: 26, height: 26)
        .contentShape(Circle())
        .offset(x: 9, y: 9)
        .gesture(resizeGesture)
    }

    // MARK: 手势

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { v in
                if moveBase == nil { moveBase = shown }
                guard let b = moveBase, canvas.width > 1, canvas.height > 1 else { return }
                var l = b
                l.x = b.x + v.translation.width / canvas.width
                l.y = b.y + v.translation.height / canvas.height
                live = l.clamped(maxBottom: maxBottom)
            }
            .onEnded { _ in
                commit()
            }
    }

    private var resizeGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { v in
                if sizeBase == nil { sizeBase = shown }
                guard let b = sizeBase, canvas.width > 1, canvas.height > 1 else { return }
                var l = b
                l.w = b.w + v.translation.width / canvas.width
                l.h = b.h + v.translation.height / canvas.height
                live = l.clamped(maxBottom: maxBottom)
            }
            .onEnded { _ in
                commit()
            }
    }

    private func commit() {
        moveBase = nil
        sizeBase = nil
        if let v = live {
            layout = v
            onCommit(v)
        }
        live = nil
    }
}
