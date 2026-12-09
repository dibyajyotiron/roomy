import SwiftUI
import AppKit

struct RootView: View {
    @Environment(AppModel.self) var model
    @Environment(\.openWindow) var openWindow
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var scheme

    @State private var orb = OrbState()
    @State private var fullScreen = false
    private var orbInset: CGFloat { fullScreen ? OrbButton.clearance : 0 }

    var body: some View {
        GeometryReader { g in
            let margin = fullScreen ? 0 : OrbButton.clearance
            let height = max(0, g.size.height - margin)
            let corner: CGFloat = fullScreen ? 0 : 16
            ZStack(alignment: .bottom) {
                content
                    .environment(\.windowSize, WindowSize(width: g.size.width, height: height - orbInset))
                    .frame(width: g.size.width, height: height)
                    .overlay(alignment: .bottom) {
                        if orb.visible { OrbGlow(state: orb).offset(y: -orbInset) }
                    }
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: corner, bottomTrailingRadius: corner))
                    .padding(.bottom, margin)

                if orb.visible {
                    OrbButton(state: orb)
                        .frame(width: OrbButton.diameter, height: OrbButton.diameter)
                        .padding(.bottom, OrbButton.clearance - OrbButton.diameter / 2)
                }
            }
            .environment(orb)
        }
        .ignoresSafeArea()
        .frame(minWidth: 940, minHeight: 600)
        .containerBackground(.clear, for: .window)
        .windowToolbarFullScreenVisibility(.onHover)
        .background(alignment: .bottom) {
            MainWindowSurface(isFullScreen: $fullScreen, hasOrb: orb.visible)
                .frame(height: OrbButton.clearance)
        }
        .onAppear { model.openMainWindow = { [openWindow] in openWindow(id: "main") } }
        .task(priority: .utility) {
            await LiquidIcon.warmPreviews()
            await FileIcon.warm(folders: model.snap.lens?.children ?? [], apps: model.snap.apps,
                                scale: displayScale, dark: scheme == .dark)
        }
    }

    @ViewBuilder var content: some View {
        let area = Area.of(model.route)
        ZStack(alignment: .topLeading) {
            AreaGround(area: area, theme: model.theme)
            // Checkup's room runs under everything, rail included; every other area sits beside its list.
            if area == .checkup {
                CheckupView(bottomInset: orbInset)
            } else {
                HStack(spacing: 0) {
                    Color.clear.frame(width: 80)
                    if area.routes.count > 1 {
                        AreaList(area: area).id(area)
                    }
                    GeometryReader { geo in
                        Detail(route: model.route)
                            // Lists scroll on under the footer and the orb, and end clear of them.
                            .contentMargins(.bottom, 84, for: .scrollContent)
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                            // A separate Settings window can recolor the active module. Keep the
                            // Settings form itself mounted while a theme swatch is being selected.
                            .id(model.route == .settings ? model.route.rawValue : "\(model.route.rawValue)·\(model.themeID)")
                    }
                }
                .padding(.bottom, orbInset)
            }
            IconRail().padding(.leading, 9).padding(.top, 64).padding(.bottom, 14)
        }
        .background { ModuleOrbSync(orb: orb) }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .overlay(alignment: model.route == .care ? .top : .bottom) { ToastView() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refreshAccess() }
        .toolbar {
            ToolbarSpacer(.flexible)
            ToolbarItem(id: "module-rescan") { ModuleRescanControl() }
                .sharedBackgroundVisibility(.hidden)
        }
    }
}

private struct ModuleRescanControl: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let route = model.route
        let visible = route != .care && AppModel.scanPart(for: route) != nil && model.footer?.route == route
        // Keep the native toolbar item's control and intrinsic size across navigation and footer registration.
        RescanButton(route: route)
            .buttonStyle(.glass)
            .disabled(!visible)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
            .opacity(visible ? 1 : 0)
    }
}

private struct ModuleOrbSync: View {
    @Environment(AppModel.self) private var model
    let orb: OrbState

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onChange(of: orbKey, initial: true) { syncOrb() }
    }

    /// Everything the orb shows on a module screen, so it updates only when one of these changes.
    var orbKey: String {
        let f = model.footer.map { "\($0.route.rawValue)\($0.title)\($0.enabled)" } ?? "-"
        return [model.route.rawValue, f, "\(model.isCleaning)", model.rescanning.sorted().joined(), "\(model.phase)", model.themeID, "\(model.finished.count)",
                "\(model.canRescan(model.route))"].joined(separator: "|")
    }

    /// The orb on every screen but Checkup (which drives its own): the screen's footer action when something is
    /// selected, otherwise a scan of what the screen shows; a spinner while either runs.
    func syncOrb() {
        let r = model.route, s = orb
        guard r != .care else { return }
        s.tint = Ground.tint(Area.of(r), model.theme)
        s.progress = nil; s.busy = false; s.enabled = true
        if model.phase == .scanning {
            let p = Double(model.finished.count) / Double(AppModel.steps.count)
            s.title = "\(Int(p * 100))%"; s.progress = p; s.help = "Scanning"; s.action = {}
        } else if model.isCleaning || model.isRescanning(r) {
            s.busy = true; s.enabled = false; s.title = ""; s.help = "Working…"
        } else if let f = model.footer, f.route == r {
            // After a scan the orb is the screen's clean-up action; it waits, dimmed, until something is selected.
            s.title = f.title; s.help = f.enabled ? f.help : "Select what to \(f.title.lowercased()) first"; s.enabled = f.enabled
            s.action = { [model] in model.footerAction?() }
        } else if AppModel.scanPart(for: r) != nil {
            s.title = "Scan"; s.enabled = model.canRescan(r)
            s.help = model.phase == .scanning ? "A Checkup scan is running" : "Scan \(r.title) again (⇧⌘R)"
            s.action = { [model] in model.rescan(model.route) }
        } else {
            orb.visible = false; return
        }
        orb.visible = true
    }

}

/// ⇧⌘R scans again what the screen shows; the orb does the same with a click.
struct RescanShortcut: View {
    @Environment(AppModel.self) var model
    var route: Route
    var body: some View {
        Button("") { model.rescan(route) }.keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(!model.canRescan(route)).opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }
}

/// Scans again just what the screen shows (Storage, Leftovers, AI Cleanup…), leaving the rest of the last scan alone.
struct RescanButton: View {
    @Environment(AppModel.self) var model
    var route: Route
    var body: some View {
        let busy = model.isRescanning(route)
        Button { model.rescan(route) } label: {
            if busy {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Rescanning…") }
            } else {
                Label("Scan Again", systemImage: "arrow.clockwise").labelStyle(.titleAndIcon)
            }
        }
        .disabled(!model.canRescan(route))
        .keyboardShortcut("r", modifiers: [.command, .shift])
        .help(model.phase == .scanning ? "A Checkup scan is running" : model.isCleaning ? "Wait for the clean to finish" : "Scan \(route.title) again (⇧⌘R)")
    }
}

struct Detail: View {
    var route: Route
    var body: some View {
        ModuleStage(route: route) { screen.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // Each destination has its own view graph. Resolve only its metadata on the first visit.
    private var screen: AnyView {
        switch route {
        case .care: AnyView(CheckupView())
        case .systemJunk, .userCache, .developer, .mail, .trash, .systemData: AnyView(CategoryScreen(route: route))
        case .artifacts: AnyView(ArtifactsView())
        case .aiCare: AnyView(AICareView())
        case .uninstaller: AnyView(UninstallerView())
        case .updates: AnyView(UpdatesView())
        case .leftovers: AnyView(LeftoversView())
        case .startup: AnyView(StartupView())
        case .slimming: AnyView(SlimmingView())
        case .lens: AnyView(AdvancedGate(kind: .lens) { DiskMapView() })
        case .large: AnyView(AdvancedGate(kind: .large) { LargeFilesView() })
        case .dups: AnyView(DuplicatesView())
        case .photos: AnyView(PhotosView())
        case .installers: AnyView(InstallersView())
        case .protection: AnyView(ProtectionView())
        case .status: AnyView(ActivityView())
        case .maintenance: AnyView(MaintenanceView())
        case .history: AnyView(HistoryView())
        case .storage: AnyView(StorageView())
        case .settings: AnyView(SettingsView())
        }
    }
}

struct ToastView: View {
    @Environment(AppModel.self) var model
    var body: some View {
        if let t = model.toast {
            Text(t).font(.system(size: 13)).padding(.horizontal, 18).padding(.vertical, 11)
                .glassEffect(.regular, in: .capsule)
                // Checkup's strip and orb own the bottom of the window, so there it sits under the headline instead.
                .padding(model.route == .care ? .top : .bottom, model.route == .care ? 214 : 92)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
