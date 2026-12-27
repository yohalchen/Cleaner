import SwiftUI
import AppKit

struct AppsView: View {
    @EnvironmentObject var state: AppState
    @State private var search = ""
    @State private var mode = 0   // 0 应用程序 / 1 隐藏组件
    @State private var selectedApp: InstalledApp?
    @State private var selectedComponent: HiddenComponent?
    @State private var leftovers: [ScanItem] = []
    @State private var loadingLeftovers = false
    @State private var confirmUninstall = false
    @State private var confirmComponent = false
    @State private var uninstalling = false
    @State private var message = ""

    private var shownApps: [InstalledApp] {
        search.isEmpty ? state.installedApps
            : state.installedApps.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    private var shownComponents: [HiddenComponent] {
        search.isEmpty ? state.hiddenComponents
            : state.hiddenComponents.filter {
                $0.name.localizedCaseInsensitiveContains(search)
                    || $0.vendor.localizedCaseInsensitiveContains(search)
            }
    }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Text(tr("卸载", "Uninstall")).font(.title2).bold()
                    Spacer()
                    Button { state.loadApps() } label: {
                        Label(state.appsLoading ? tr("读取中…", "Loading…") : tr("刷新", "Refresh"), systemImage: "arrow.clockwise")
                    }
                    .disabled(state.appsLoading)
                }
                .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 8)
                Picker("", selection: $mode) {
                    Text(tr("应用程序（\(state.installedApps.count)）", "Apps (\(state.installedApps.count))")).tag(0)
                    Text(tr("隐藏组件（\(state.hiddenComponents.count)）", "Hidden Components (\(state.hiddenComponents.count))")).tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 16).padding(.bottom, 8)
                TextField(mode == 0 ? tr("搜索应用", "Search apps") : tr("搜索隐藏组件", "Search hidden components"), text: $search)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal, 16).padding(.bottom, 8)
                if mode == 0 {
                    appList
                } else {
                    componentList
                }
            }
            .frame(minWidth: 340, idealWidth: 420)

            VStack(alignment: .leading, spacing: 14) {
                if mode == 1, let comp = selectedComponent {
                    componentDetail(comp)
                } else if mode == 0, let app = selectedApp {
                    appDetail(app)
                } else {
                    EmptyStateView(icon: "app.badge", title: mode == 0 ? tr("选择一个应用", "Select an app") : tr("选择一个隐藏组件", "Select a hidden component"),
                                   message: mode == 0
                                       ? tr("左侧选择应用后，这里显示其残留文件与卸载选项。", "Select an app to review its related files and uninstall options.")
                                       : tr("隐藏组件不在「应用程序」中（如微软自动更新）。左侧选择后，这里列出将删除的全部文件。", "Hidden components are stored outside Applications. Select one to review all files to remove."))
                }
            }
            .padding(18)
            .frame(minWidth: 320)
        }
        .onAppear {
            if state.installedApps.isEmpty && state.hiddenComponents.isEmpty { state.loadApps() }
        }
        .onChange(of: selectedApp) { _, app in
            guard let app else { leftovers = []; return }
            loadingLeftovers = true
            message = ""
            Task.detached {
                let items = AppInventory.leftovers(for: app)
                await MainActor.run { leftovers = items; loadingLeftovers = false }
            }
        }
        .onChange(of: selectedComponent) { _, _ in message = "" }
        .confirmationDialog(tr("卸载「\(selectedApp?.name ?? "")」？", "Uninstall “\(selectedApp?.name ?? "")”?"),
                            isPresented: $confirmUninstall, titleVisibility: .visible) {
            Button(tr("移入废纸篓", "Move to Trash"), role: .destructive) { uninstallApp() }
            Button(tr("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("应用本体与 \(leftovers.count) 项残留文件将移入废纸篓，可恢复。系统应用或需要管理员权限的应用可能失败。", "The app and \(leftovers.count) related items will be moved to Trash. System apps and protected files may require administrator access."))
        }
        .sheet(isPresented: $confirmComponent) {
            if let comp = selectedComponent {
                componentConfirmSheet(comp)
            }
        }
    }

    // MARK: 左侧列表

    @ViewBuilder private var appList: some View {
        if state.installedApps.isEmpty && !state.appsLoading {
            EmptyStateView(icon: "app.badge", title: tr("尚未读取", "Not loaded"),
                           message: tr("点击「刷新」读取已安装应用及大小。", "Click Refresh to load installed apps and their sizes."))
        } else {
            List(shownApps, selection: $selectedApp) { app in
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                        .resizable().frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(app.name).lineLimit(1)
                        Text(app.version.map { tr("版本 \($0)", "Version \($0)") } ?? app.path)
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(formatBytes(app.size)).monospacedDigit().foregroundStyle(.secondary)
                }
                .tag(app)
            }
            .listStyle(.inset)
        }
    }

    @ViewBuilder private var componentList: some View {
        if state.hiddenComponents.isEmpty && !state.appsLoading {
            EmptyStateView(icon: "eye.slash", title: tr("未发现隐藏组件", "No hidden components found"),
                           message: tr("已扫描系统与用户 Application Support 等位置，未发现不在「应用程序」中的组件。", "No hidden components were found in system or user Application Support folders."))
        } else {
            List(shownComponents, selection: $selectedComponent) { comp in
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: comp.mainPath))
                        .resizable().frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(comp.name).lineLimit(1)
                            badge(tr("隐藏组件", "Hidden Components"))
                            if !comp.systemFiles.isEmpty { badge(tr("系统级", "System")) }
                        }
                        Text("\(comp.vendor)\(comp.version.map { tr(" · 版本 \($0)", " · Version \($0)") } ?? "") · \(comp.mainPath)")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(formatBytes(comp.size)).monospacedDigit().foregroundStyle(.secondary)
                }
                .tag(comp)
            }
            .listStyle(.inset)
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2).bold()
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(.orange.opacity(0.18), in: Capsule())
            .foregroundStyle(.orange)
    }

    // MARK: 右侧详情：普通应用

    @ViewBuilder private func appDetail(_ app: InstalledApp) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                .resizable().frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.title3).bold()
                Text(app.bundleID ?? tr("无 Bundle ID", "No Bundle ID")).font(.caption).foregroundStyle(.secondary)
                Text("\(formatBytes(app.size)) · \(app.path)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        Divider()
        HStack {
            Text(tr("残留文件", "Related Files")).font(.headline)
            Spacer()
            if loadingLeftovers { ProgressView().controlSize(.small) }
        }
        if leftovers.isEmpty && !loadingLeftovers {
            Text(tr("未发现该应用在用户资源库中的残留文件。", "No related files found in your Library."))
                .font(.callout).foregroundStyle(.secondary)
        } else {
            List(leftovers) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.name).lineLimit(1)
                        Text(item.path).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(formatBytes(item.size)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .listStyle(.inset)
            .frame(minHeight: 140)
        }
        if !message.isEmpty {
            Text(message).font(.callout).foregroundStyle(.secondary)
        }
        Spacer()
        Button(role: .destructive) { confirmUninstall = true } label: {
            Label(tr("卸载应用及残留（移入废纸篓）", "Move app and related files to Trash"), systemImage: "trash")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(app.path == "/Applications/Cleaner.app")
        if app.path == "/Applications/Cleaner.app" {
            Text(tr("不能卸载正在运行的 Cleaner 本身。", "Cleaner cannot uninstall itself while running.")).font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: 右侧详情：隐藏组件

    @ViewBuilder private func componentDetail(_ comp: HiddenComponent) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: comp.mainPath))
                .resizable().frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(comp.name).font(.title3).bold()
                    badge(tr("隐藏组件", "Hidden Components"))
                    if !comp.systemFiles.isEmpty { badge(tr("系统级", "System")) }
                }
                Text("\(comp.vendor)\(comp.version.map { tr(" · 版本 \($0)", " · Version \($0)") } ?? "")")
                    .font(.caption).foregroundStyle(.secondary)
                Text(comp.bundleID ?? tr("无 Bundle ID", "No Bundle ID")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(formatBytes(comp.size)).bold().monospacedDigit()
        }
        Text(tr(comp.detail, comp.englishDetail)).font(.callout).foregroundStyle(.secondary)
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(tr(comp.impact, comp.englishImpact)).font(.callout)
        }
        .padding(10)
        .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        Divider()
        Text(tr("将删除的文件（\(comp.files.count) 项）", "Files to remove (\(comp.files.count))")).font(.headline)
        List {
            if !comp.systemFiles.isEmpty {
                Section(tr("系统级 · 需管理员授权删除（\(comp.systemFiles.count)）", "System · Requires administrator approval (\(comp.systemFiles.count))")) {
                    ForEach(comp.systemFiles) { fileRow($0) }
                }
            }
            if !comp.userFiles.isEmpty {
                Section(tr("用户级 · 移入废纸篓（\(comp.userFiles.count)）", "User · Move to Trash (\(comp.userFiles.count))")) {
                    ForEach(comp.userFiles) { fileRow($0) }
                }
            }
        }
        .listStyle(.inset)
        .frame(minHeight: 160)
        if !message.isEmpty {
            Text(message).font(.callout).foregroundStyle(.secondary)
        }
        Button(role: .destructive) { confirmComponent = true } label: {
            Label(uninstalling ? tr("卸载中…", "Uninstalling…") : tr("卸载该隐藏组件…", "Uninstall Component…"), systemImage: "trash")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(uninstalling)
    }

    private func fileRow(_ file: ComponentFile) -> some View {
        HStack {
            Text(file.path).font(.caption).lineLimit(2)
            Spacer()
            Text(formatBytes(file.size)).font(.caption).monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    /// 删前确认：完整列出将删除的文件，确认后才执行。
    private func componentConfirmSheet(_ comp: HiddenComponent) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("确认卸载「\(comp.name)」？", "Uninstall “\(comp.name)”?")).font(.title3).bold()
            Text(tr(comp.impact, comp.englishImpact)).font(.callout).foregroundStyle(.secondary)
            List {
                if !comp.systemFiles.isEmpty {
                    Section(tr("系统级 · 管理员授权后直接删除，不进废纸篓（\(comp.systemFiles.count)）", "System · Permanently delete with administrator approval, bypassing Trash (\(comp.systemFiles.count))")) {
                        ForEach(comp.systemFiles) { fileRow($0) }
                    }
                }
                if !comp.userFiles.isEmpty {
                    Section(tr("用户级 · 移入废纸篓，可恢复（\(comp.userFiles.count)）", "User · Move to Trash, recoverable (\(comp.userFiles.count))")) {
                        ForEach(comp.userFiles) { fileRow($0) }
                    }
                }
            }
            .listStyle(.inset)
            .frame(minHeight: 220)
            HStack {
                Spacer()
                Button(tr("取消", "Cancel"), role: .cancel) { confirmComponent = false }
                Button(tr("确认卸载", "Confirm Uninstall"), role: .destructive) {
                    confirmComponent = false
                    uninstallComponent(comp)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 620, height: 520)
    }

    // MARK: 执行卸载

    private func uninstallApp() {
        guard let app = selectedApp else { return }
        let paths = [app.path] + leftovers.map(\.path)
        Task.detached {
            let outcome = Cleaner.trash(paths: paths)
            await MainActor.run {
                message = outcome.failedPaths.isEmpty
                    ? tr("已卸载，\(outcome.removedPaths.count) 项移入废纸篓。", "Uninstalled. Moved \(outcome.removedPaths.count) items to Trash.")
                    : tr("成功 \(outcome.removedPaths.count) 项，失败 \(outcome.failedPaths.count) 项（可能需要管理员权限）。", "Removed \(outcome.removedPaths.count) items, \(outcome.failedPaths.count) failed. Administrator access may be required.")
                HistoryStore.shared.append(HistoryRecord(date: Date(), kind: "卸载",
                    detail: app.name, bytes: app.size))
                state.history = HistoryStore.shared.load()
                selectedApp = nil
                state.loadApps()
            }
        }
    }

    private func uninstallComponent(_ comp: HiddenComponent) {
        uninstalling = true
        message = ""
        Task.detached {
            let outcome = HiddenComponents.uninstall(comp)
            await MainActor.run {
                uninstalling = false
                message = outcome.failedPaths.isEmpty
                    ? tr("已卸载「\(comp.name)」，共删除 \(outcome.removedPaths.count) 项（\(formatBytes(outcome.freedBytes))）。", "Uninstalled “\(comp.name)”. Removed \(outcome.removedPaths.count) items (\(formatBytes(outcome.freedBytes))).")
                    : tr("已删除 \(outcome.removedPaths.count) 项，失败 \(outcome.failedPaths.count) 项：\(outcome.failedPaths.first?.1 ?? "")", "Removed \(outcome.removedPaths.count) items, \(outcome.failedPaths.count) failed: \(outcome.failedPaths.first?.1 ?? "")")
                HistoryStore.shared.append(HistoryRecord(date: Date(), kind: "卸载",
                    detail: tr("隐藏组件 \(comp.name)", "Hidden component \(comp.name)"), bytes: outcome.freedBytes))
                state.history = HistoryStore.shared.load()
                if outcome.failedPaths.isEmpty { selectedComponent = nil }
                state.loadApps()
            }
        }
    }
}
struct LoginItemsView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("登录项与后台项目", "Login & Background Items")).font(.title2).bold()
                    Text(tr("读取 LaunchAgents / LaunchDaemons 配置（只读展示，删除请在访达中确认后移入废纸篓）。", "Read-only list of LaunchAgents and LaunchDaemons. Review files in Finder before moving them to Trash."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button { state.loadLoginItems() } label: {
                    Label(tr("刷新", "Refresh"), systemImage: "arrow.clockwise")
                }
            }
            .padding(18)
            Divider()

            HStack(spacing: 12) {
                Image(systemName: "gearshape.2").foregroundStyle(Brand.primary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("Cleaner助手（cn.yohal.Cleaner.Agent）", "Cleaner Helper (cn.yohal.Cleaner.Agent)")).bold()
                    Text(tr("状态：\(displayName(state.agentStatus)) · 通过 ServiceManagement 注册，负责后台磁盘提醒", "Status: \(displayName(state.agentStatus)) · Disk alerts via ServiceManagement"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(state.agentStatus == "已启用" ? tr("停用助手", "Disable Helper") : tr("启用助手", "Enable Helper")) { state.toggleAgent() }
                    .buttonStyle(.bordered)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.quaternary.opacity(0.3))
            Divider()

            if state.loginItems.isEmpty {
                EmptyStateView(icon: "person.crop.circle.badge.checkmark", title: tr("尚未读取", "Not loaded"),
                               message: tr("点击「刷新」读取登录项与后台项目。", "Click Refresh to load login and background items."))
            } else {
                List {
                    ForEach(["用户", "系统", "后台守护"] as [String], id: \.self) { (scope: String) in
                        let items = state.loginItems.filter { $0.scope == scope }
                        if !items.isEmpty {
                            Section("\(displayName(scope)) (\(items.count))") {
                                ForEach(items) { item in
                                    HStack(spacing: 10) {
                                        Image(systemName: item.enabled ? "checkmark.circle.fill" : "pause.circle")
                                            .foregroundStyle(item.enabled ? Brand.primary : Color.secondary)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(item.label).lineLimit(1)
                                            Text(item.program ?? item.path)
                                                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                        Spacer()
                                        Button {
                                            NSWorkspace.shared.activateFileViewerSelecting(
                                                [URL(fileURLWithPath: item.path)])
                                        } label: { Image(systemName: "folder") }
                                            .buttonStyle(.borderless).help(tr("在访达中显示配置文件", "Reveal configuration in Finder"))
                                    }
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .onAppear { if state.loginItems.isEmpty { state.loadLoginItems() } else { state.refreshAgentStatus() } }
    }
}

private extension HiddenComponent {
    var englishDetail: String {
        switch name {
        case "Microsoft AutoUpdate": return "Updates Microsoft Office apps from the system Application Support folder."
        case "Google Software Update": return "Keystone updates Google apps such as Chrome from /Library/Google."
        default: return "This component is outside Applications at \(mainPath)."
        }
    }

    var englishImpact: String {
        switch name {
        case "Microsoft AutoUpdate": return "Office will no longer update automatically. Download updates manually or reinstall Office to restore the updater. Documents, installed apps and receipts are retained."
        case "Google Software Update": return "Chrome and other Google apps will stop updating automatically. Download new versions manually. Installed apps are retained."
        default: return "Removing this component and its startup items or helpers may disable updates or background services. Reinstall the related app to restore them."
        }
    }
}
