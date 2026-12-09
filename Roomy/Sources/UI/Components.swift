import SwiftUI
import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

// MARK: - Surfaces

struct Glass: ViewModifier {
    var radius: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Palette.surfaceLine, lineWidth: 0.5))
    }
}

extension View {
    func glass(_ radius: CGFloat = 12) -> some View { modifier(Glass(radius: radius)) }
}

/// Every module opens the same way on the window background: its liquid icon, a large title, one line on what it does,
/// and the one number that matters.
struct ScreenHeader<Trailing: View>: View {
    @Environment(AppModel.self) var model
    var icon: Route? = nil
    var title: String
    var subtitle: String
    var value: String? = nil
    var valueCaption: String? = nil
    /// Context for the number, smaller than the caption: a total, or how much waits for you to choose.
    var valueDetail: String? = nil
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            LiquidIcon(route: icon ?? model.route, size: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 30, weight: .bold)).tracking(-0.6)
                Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 620, alignment: .leading)
            }
            Spacer(minLength: 16)
            if let value {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(value).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                    if let valueCaption { Text(valueCaption).font(.system(size: 12)).foregroundStyle(.secondary) }
                    if let valueDetail { Text(valueDetail).font(.system(size: 11)).foregroundStyle(Palette.ink3).monospacedDigit().padding(.top, 2) }
                }
                .fixedSize()
            }
            trailing
        }
        .padding(.horizontal, 28).padding(.top, 54).padding(.bottom, 18)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(icon: Route? = nil, title: String, subtitle: String, value: String? = nil, valueCaption: String? = nil, valueDetail: String? = nil) {
        self.init(icon: icon, title: title, subtitle: subtitle, value: value, valueCaption: valueCaption, valueDetail: valueDetail) { EmptyView() }
    }
}

struct SectionLabel: View {
    var title: String
    var bytes: Int64? = nil
    var note: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.ink2)
                if let bytes { Text("· \(Fmt.bytes(bytes))").font(.system(size: 12)).foregroundStyle(Palette.ink3).contentTransition(.numericText()) }
            }
            if let note { Text(note).font(.system(size: 12)).foregroundStyle(Palette.ink3).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 18).padding(.bottom, 8).padding(.horizontal, 2)
    }
}

// MARK: - Controls

struct CheckMark: View {
    var on: Bool
    var tint: Color = Palette.accent
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .strokeBorder(on ? tint : Palette.ink3, lineWidth: 1.5)
                .background(RoundedRectangle(cornerRadius: 6.5, style: .continuous).fill(on ? tint : .clear))
                .shadow(color: on ? tint.opacity(0.45) : .clear, radius: 4, y: 1)
            Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(.white)
                .scaleEffect(on ? 1 : 0.2).opacity(on ? 1 : 0)
        }
        .frame(width: 20, height: 20)
        .animation(.spring(duration: 0.25, bounce: 0.2), value: on)
    }
}

struct Tag: View {
    var text: String
    var color: Color? = nil
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            .padding(.horizontal, 8).frame(height: 20)
            .background(Capsule().fill((color ?? .secondary).opacity(0.16)))
            .foregroundStyle(color ?? .secondary)
    }
}

struct ClassTag: View {
    var cls: SafetyClass
    var body: some View { Tag(text: cls.label, color: cls.color) }
}

// MARK: - Icons and thumbnails

private struct IconRequest: Equatable {
    let path: String
    let pixels: Int
    let dark: Bool
    var key: NSString { "\(pixels):\(dark):\(path)" as NSString }
}

private actor IconCache {
    static let shared = IconCache()
    private let sources = NSCache<NSString, NSImage>()
    // NSCache supports concurrent access. A finished bitmap can be used in the first layout.
    private nonisolated(unsafe) static let bitmaps: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 12 * 1024 * 1024
        return cache
    }()

    private init() { sources.countLimit = 256 }

    nonisolated static func cached(_ request: IconRequest) -> CGImage? {
        bitmaps.object(forKey: request.key)
    }

    func icon(_ request: IconRequest) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if let image = Self.cached(request) { return image }
        let (path, pixels, dark) = (request.path, request.pixels, request.dark)
        let source: NSImage
        if let cached = sources.object(forKey: path as NSString) {
            source = cached
        } else {
            source = NSWorkspace.shared.icon(forFile: Paths.expand(path))
            sources.setObject(source, forKey: path as NSString)
        }
        // Finder's NSImage can resolve or decode its representation lazily on first draw.
        // Hand SwiftUI a ready-to-composite bitmap at the actual display resolution.
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let appearance = NSAppearance(named: dark ? .darkAqua : .aqua) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        appearance.performAsCurrentDrawingAppearance {
            source.draw(in: CGRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero,
                        operation: .copy, fraction: 1, respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high])
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let image = context.makeImage() else { return nil }
        Self.bitmaps.setObject(image, forKey: request.key, cost: image.bytesPerRow * image.height)
        return image
    }
}

/// The real icon Finder shows for an app, file or folder.
struct FileIcon: View {
    var path: String
    var size: CGFloat = 28
    @Environment(\.displayScale) private var scale
    @Environment(\.colorScheme) private var scheme
    @State private var loaded: (IconRequest, CGImage)?

    var body: some View {
        let request = IconRequest(path: path, pixels: max(1, Int((size * scale).rounded(.up))), dark: scheme == .dark)
        Group {
            if let image = loaded?.0 == request ? loaded?.1 : IconCache.cached(request) {
                Image(decorative: image, scale: scale).resizable().interpolation(.high)
            } else {
                Color.clear.task(id: request) {
                    guard let image = await IconCache.shared.icon(request), !Task.isCancelled else { return }
                    loaded = (request, image)
                }
            }
        }
        .frame(width: size, height: size)
    }

    /// Prime the first visible Finder rows from the previous scan while Checkup is on screen.
    nonisolated static func warm(folders: [LensNode], apps: [AppRecord], scale: CGFloat, dark: Bool) async {
        let folders = folders.prefix(12).map { ($0.other || $0.path.hasPrefix("macos:") ? "/System" : $0.path, 22) }
        let biggest = apps.map { (path: $0.path, bytes: $0.bytes + $0.relatedBytes) }.sorted { $0.bytes > $1.bytes }
        let appRows = biggest.prefix(12).map { ($0.path, 30) }
        for (path, points) in folders + appRows {
            guard !Task.isCancelled else { return }
            _ = await IconCache.shared.icon(IconRequest(path: path, pixels: Int((CGFloat(points) * scale).rounded(.up)), dark: dark))
        }
    }
}

/// Quick Look's thumbnail when there is one (photos, videos, PDFs), the Finder icon otherwise.
struct Thumbnail: View {
    var path: String
    var size: CGFloat = 40
    @State private var image: NSImage?
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) } else { FileIcon(path: path, size: size) }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .task(id: path) {
            let req = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: Paths.expand(path)), size: CGSize(width: size, height: size),
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
            if let r = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) {
                withAnimation(.easeOut(duration: 0.2)) { image = r.nsImage }
            }
        }
    }
}

/// A tool's real app icon (installed app, found by bundle ID). Tools without an app get their SF Symbol.
struct ToolBadge: View {
    var tool: AITool?
    var name: String
    var size: CGFloat = 22
    static let bundleIDs: [String: [String]] = [
        "Cursor": ["com.todesktop.230313mzl4w4u92"], "Windsurf": ["com.exafunction.windsurf"], "Antigravity": ["com.google.antigravity"],
        "Claude": ["com.anthropic.claudefordesktop"], "Claude Code": ["com.anthropic.claudefordesktop"], "Codex": ["com.openai.codex", "com.openai.chat"],
        "ChatGPT": ["com.openai.chat"], "LM Studio": ["ai.elementlabs.lmstudio"], "Ollama": ["com.electron.ollama"], "OpenCode": ["ai.opencode.desktop"],
        "Qoder": ["com.qoder.ide"],
    ]
    static let symbols: [String: String] = ["Claude Code": "terminal.fill", "Cursor": "cursorarrow.rays", "Windsurf": "wind", "Antigravity": "arrow.up.forward.circle.fill",
                                            "OpenClaw": "terminal.fill", "GitHub Copilot CLI": "chevron.left.forwardslash.chevron.right", "Hugging Face": "face.smiling",
                                            "OpenCode": "chevron.left.forwardslash.chevron.right", "Ollama": "cube.fill", "Qoder": "q.square.fill"]
    @State private var found: (name: String, path: String?)?
    var body: some View {
        Group {
            if let p = tool?.appPath ?? (found?.name == name ? found?.path : nil) {
                FileIcon(path: p, size: size)
            } else {
                // No app to borrow an icon from: the tool's symbol on a neutral disc, like a generic Finder item.
                Image(systemName: Self.symbols[name] ?? "terminal")
                    .font(.system(size: size * 0.46, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: size, height: size)
                    .background(Circle().fill(.quaternary))
                    .accessibilityHidden(true)
            }
        }
        .task(id: tool?.appPath == nil ? name : nil) {
            guard tool?.appPath == nil, let ids = Self.bundleIDs[name] else { return }
            let path = await Task.detached(priority: .utility) { () -> String? in
                for id in ids {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return url.path }
                }
                return nil
            }.value
            if !Task.isCancelled { found = (name, path) }
        }
    }
}

/// Resolve the installed application behind a cleanup entry away from row layout.
private actor AppIconLookup {
    static let shared = AppIconLookup()
    private lazy var apps: [(name: String, path: String)] = (Paths.children("/Applications") + Paths.children(HOME + "/Applications"))
        .filter { $0.hasSuffix(".app") }.map { (Paths.name($0).replacingOccurrences(of: ".app", with: "").lowercased(), $0) }
        .sorted { $0.0.count > $1.0.count }

    func path(for titles: [String]) -> String? {
        for title in titles {
            let text = title.lowercased()
            if let app = apps.first(where: { $0.name.count > 2 && text.contains($0.name) }) { return app.path }
        }
        return nil
    }
}

struct ManagedItemIcon: View {
    let titles: [String]
    @State private var resolved: (titles: [String], path: String)?
    var body: some View {
        Group {
            if let resolved, resolved.titles == titles { FileIcon(path: resolved.path, size: 36) }
            else { Image(systemName: "gearshape.2.fill").font(.system(size: 20)).foregroundStyle(Palette.ink3) }
        }
        .task(id: titles) {
            let path = await AppIconLookup.shared.path(for: titles)
            if !Task.isCancelled { resolved = path.map { (titles, $0) } }
        }
    }
}

/// Build result rows as they enter the scroll viewport, including their Finder icons.
struct ListCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        LazyVStack(spacing: 0) { content }
        .padding(6)
        .glass(16)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Space between rows; the rows' own hover pills separate them.
struct RowDivider: View { var body: some View { Color.clear.frame(height: 2) } }

/// Fades and rises into place, after `delay`. Still under Reduce Motion.
struct RiseIn: ViewModifier {
    var delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .onAppear {
                guard !shown, !reduceMotion else { return }
                withAnimation(.smooth(duration: 0.42).delay(delay)) { shown = true }
            }
    }
}

/// What the orb does on a module screen: the footer's action, named in a word.
struct FooterSpec: Equatable {
    var route: Route
    var title: String
    var help: String
    var enabled: Bool

    /// "Move to Trash…" → "Trash", "Open Checkup" → "Checkup", "Clean Selected" → "Clean".
    static func short(_ label: String) -> String {
        let t = label.replacingOccurrences(of: "…", with: "").replacingOccurrences(of: "...", with: "").trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("Move to Trash") { return "Trash" }
        let w = t.split(separator: " ").map(String.init)
        if w.first == "Open", w.count > 1 { return w[1] }
        return w.first ?? t
    }
}

/// The selection on a module screen, on two glass capsules either side of the orb: what's selected and where it goes
/// on the left, what the orb will do and Safe mode on the right. The orb itself is the screen's one action, and
/// Return does the same.
struct FooterBar: View {
    @Environment(AppModel.self) var model
    var bytes: Int64
    var count: Int
    var label: String
    var note: String
    var enabled: Bool = true
    /// Shown instead of the selected size, for actions that aren't about space ("3 tasks to run").
    var headline: String? = nil
    var action: () -> Void
    @State private var route: Route?

    var on: Bool { !(bytes == 0 && count == 0) && enabled }

    var body: some View {
        // The orb sits at the window's centre, which is left of this column's centre by half of what's beside it (the
        // rail, and the area's list when it has one). The capsules leave a gap there for it.
        let area = Area.of(model.route)
        let inset: CGFloat = 80 + (area.routes.count > 1 ? 236 : 0)
        GeometryReader { geo in
            let cx = geo.size.width / 2 - inset / 2
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(headline ?? Fmt.bytes(bytes)).font(.system(size: 15, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                    if headline == nil {
                        Text("\(count) item\(count == 1 ? "" : "s") selected").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 9)
                .glassEffect(.regular, in: .capsule)
                .frame(width: max(0, cx - 68 - 24), alignment: .leading)
                .padding(.leading, 24)
                Color.clear.frame(width: 136, height: 1)
                trailing.frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 24)
            }
            .frame(height: geo.size.height)
        }
        .frame(height: 58)
        .padding(.bottom, 14).padding(.top, 6)
        .background { Button("", action: action).keyboardShortcut(.defaultAction).disabled(!on).opacity(0).accessibilityHidden(true) }
        .animation(.snappy, value: bytes)
        .onAppear { route = model.route; register() }
        .onChange(of: "\(label)|\(on)|\(model.route.rawValue)") { register() }
        .onDisappear { if let r = route, model.footer?.route == r { model.footer = nil; model.footerAction = nil } }
    }

    /// What the orb will do, where it goes, and Safe mode.
    var trailing: some View {
        HStack(spacing: 10) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(label).font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? .primary : .secondary).lineLimit(1)
                Text(note).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
                if model.safeMode {
                    Label("Safe mode", systemImage: "shield.lefthalf.filled").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.ok)
                        .help("Nothing is removed while Safe mode is on. Turn it off in Settings.")
                }
            }
        .padding(.horizontal, 18).padding(.vertical, 9)
        .glassEffect(.regular, in: .capsule)
    }

    func register() {
        guard let r = route ?? Optional(model.route) else { return }
        model.footerAction = action
        let spec = FooterSpec(route: r, title: FooterSpec.short(label), help: label, enabled: on)
        if model.footer != spec { model.footer = spec }
    }
}

/// A module with nothing to show yet opens like a title page: its glass icon large on the left in a pool of its own
/// light, and on the right the title, a line of explanation and what to do.
struct EmptyState<Actions: View>: View {
    @Environment(AppModel.self) var model
    var symbol: String
    var title: String
    var text: String
    @ViewBuilder var actions: Actions
    var body: some View {
        let st = LiquidStyle.of(model.route)
        HStack(spacing: 44) {
            LiquidIcon(route: model.route, size: 168)
                .background(Circle().fill(st.mid.opacity(0.35)).frame(width: 300, height: 300).blur(radius: 70))
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.system(size: 30, weight: .bold)).tracking(-0.5)
                Text(text).font(.system(size: 14)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 360, alignment: .leading)
                actions.padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 40)
    }
}

extension EmptyState where Actions == EmptyView {
    init(symbol: String, title: String, text: String) { self.init(symbol: symbol, title: title, text: text) { EmptyView() } }
}

struct NotScannedYet: View {
    @Environment(AppModel.self) var model
    var body: some View {
        if model.phase == .scanning {
            EmptyState(symbol: "magnifyingglass", title: "Scanning…", text: "Results appear here as soon as this part of the scan finishes.") { ProgressView().controlSize(.small) }
        } else {
            EmptyState(symbol: model.route.symbol, title: "Not scanned yet", text: "Run a Checkup to scan your Mac. Nothing is changed while it scans.") {
                Button("Scan Now") { model.scanAll() }.buttonStyle(.glassProminent).controlSize(.large)
            }
        }
    }
}

/// Hover highlight for list rows: a soft rounded pill, without changing layout.
struct RowHover: ViewModifier {
    @State private var hover = false
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(hover ? 0.07 : 0)))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onHover { h in withAnimation(.easeOut(duration: 0.14)) { hover = h } }
    }
}
extension View { func rowHover() -> some View { modifier(RowHover()) } }

extension Color {
    /// The same colour turned round the hue circle by `degrees`.
    func hueShifted(_ degrees: Double) -> Color {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .gray
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
        let nh = (Double(h) + degrees / 360).truncatingRemainder(dividingBy: 1)
        return Color(hue: nh < 0 ? nh + 1 : nh, saturation: Double(sat), brightness: Double(b), opacity: Double(a))
    }

    func mix(with other: Color, by f: Double) -> Color {
        let a = NSColor(self).usingColorSpace(.sRGB) ?? .white, b = NSColor(other).usingColorSpace(.sRGB) ?? .white
        return Color(red: a.redComponent + (b.redComponent - a.redComponent) * f, green: a.greenComponent + (b.greenComponent - a.greenComponent) * f,
                     blue: a.blueComponent + (b.blueComponent - a.blueComponent) * f)
    }
}

func reveal(_ path: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: Paths.expand(path))]) }

/// Kind of file in plain words: "Disk image", "MPEG-4 movie", "VMware virtual machine".
func fileKind(_ path: String) -> String {
    let url = URL(fileURLWithPath: Paths.expand(path))
    if let t = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType, let d = t.localizedDescription { return d.prefix(1).uppercased() + d.dropFirst() }
    return url.pathExtension.isEmpty ? "File" : url.pathExtension.uppercased() + " file"
}

func opensWith(_ path: String) -> (name: String, path: String)? {
    guard let app = NSWorkspace.shared.urlForApplication(toOpen: URL(fileURLWithPath: Paths.expand(path))) else { return nil }
    return ((app.lastPathComponent as NSString).deletingPathExtension, app.path)
}
