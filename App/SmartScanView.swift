import SwiftUI

struct SmartScanView: View {
    @Binding var showDashboard: Bool
    @EnvironmentObject var state: AppState
    @State private var confirmClean = false
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            resultsList
            if !state.statusMessage.isEmpty {
                Divider()
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.primary)
                    Text(state.statusMessage).font(.callout)
                    Spacer()
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        .modifier(ConfirmTrashModifier(presented: $confirmClean,
                                       count: state.results.flatMap(\.items).filter(\.selected).count,
                                       bytes: state.selectedJunk) { state.cleanSelected() })
    }

    private var header: some View {
        HStack(spacing: 16) {
            Button { showDashboard = true } label: {
                Label(tr("首页", "Home"), systemImage: "chevron.left")
            }
            ZStack {
                Circle().stroke(Brand.primary.opacity(0.2), lineWidth: 10)
                Circle().trim(from: 0, to: state.results.isEmpty ? 0 : 1)
                    .stroke(LinearGradient(colors: [Brand.primary, Brand.primaryLight], startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.8), value: state.results.count)
                VStack(spacing: 0) {
                    Text(state.results.isEmpty ? "—" : formatBytes(state.totalJunk))
                        .font(.title3).bold()
                    Text(tr("可清理", "To clean")).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 96, height: 96)

            VStack(alignment: .leading, spacing: 4) {
                Text(tr("智能扫描", "Smart Scan")).font(.title2).bold()
                if let date = state.lastScanDate {
                    Text(tr("上次扫描：\(date.formatted(date: .abbreviated, time: .shortened))", "Last scan: \(date.formatted(date: .abbreviated, time: .shortened))"))
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text(tr("尚未扫描", "Not scanned yet")).font(.callout).foregroundStyle(.secondary)
                }
                if !state.results.isEmpty {
                    Text(tr("已选 \(formatBytes(state.selectedJunk))，清理将移入废纸篓，可恢复。", "\(formatBytes(state.selectedJunk)) selected. Items will be moved to Trash and can be restored."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !state.results.isEmpty {
                Button(role: .destructive) { confirmClean = true } label: {
                    Label(state.cleaning ? tr("清理中…", "Cleaning…") : tr("清理所选", "Clean Selected"), systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .disabled(state.selectedJunk == 0 || state.cleaning)
            }
            Button { state.runSmartScan() } label: {
                Label(tr("重新扫描", "Scan Again"), systemImage: "magnifyingglass")
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.primary)
            .disabled(state.scanning || state.cleaning)
        }
        .padding(18)
    }

    private var resultsList: some View {
        List {
            ForEach(state.results) { result in
                Section {
                    if expanded.contains(result.id) {
                        ForEach(result.items.prefix(100)) { item in
                            HStack(spacing: 10) {
                                Toggle("", isOn: Binding(
                                    get: { item.selected },
                                    set: { _ in state.toggleItem(category: result.category, path: item.path) }))
                                    .labelsHidden()
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name).lineLimit(1)
                                    Text(item.path).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text(formatBytes(item.size)).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                        if result.items.count > 100 {
                            Text(tr("仅显示前 100 项，共 \(result.items.count) 项", "Showing the first 100 of \(result.items.count) items"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    HStack(spacing: 10) {
                        Image(systemName: result.category.icon).foregroundStyle(Brand.primary)
                        Text(displayName(result.category.rawValue)).font(.headline)
                        Text(tr("\(result.items.count) 项", "\(result.items.count) items")).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(formatBytes(result.totalSize)).bold().monospacedDigit()
                        Button(expanded.contains(result.id) ? tr("收起", "Collapse") : tr("详情", "Details")) {
                            if expanded.contains(result.id) { expanded.remove(result.id) }
                            else { expanded.insert(result.id) }
                        }
                        .buttonStyle(.borderless)
                        Button(tr("全选", "Select All")) { state.setCategorySelected(result.category, true) }
                            .buttonStyle(.borderless)
                        Button(tr("全不选", "Deselect All")) { state.setCategorySelected(result.category, false) }
                            .buttonStyle(.borderless)
                    }
                }
            }
        }
        .listStyle(.inset)
    }
}

/// 系统垃圾页：复用智能扫描结果中的垃圾/缓存/日志/废纸篓分类，并提供清空废纸篓。
struct JunkView: View {
    @EnvironmentObject var state: AppState
    @State private var confirmEmpty = false
    @State private var message = ""

    var body: some View {
        VStack(spacing: 0) {
            if !state.results.isEmpty {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("系统垃圾", "System Junk")).font(.title2).bold()
                        Text(tr("缓存、日志与废纸篓。", "Caches, logs and Trash."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(role: .destructive) { confirmEmpty = true } label: {
                        Label(tr("清空废纸篓", "Empty Trash"), systemImage: "trash.slash")
                    }
                    .buttonStyle(.bordered)
                    Button { state.runSmartScan() } label: {
                        Label(tr("重新扫描", "Scan Again"), systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent).tint(Brand.primary)
                    .disabled(state.scanning || state.cleaning)
                }
                .padding(18)
                Divider()
            }
            if state.scanning {
                ProgressView(state.scanPhase).controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if state.results.isEmpty {
                ScanPrompt(icon: "trash.fill", title: tr("系统垃圾", "System Junk"),
                           explanation: tr("检查应用缓存、系统垃圾、日志和废纸篓。扫描不会删除文件。", "Check app caches, system junk, logs and Trash. Scanning will not delete any files."),
                           completed: false) { state.runSmartScan() }
            } else {
                List(state.results.filter { [.systemJunk, .appCache, .logs, .trash].contains($0.category) }) { result in
                    HStack {
                        Image(systemName: result.category.icon).foregroundStyle(Brand.primary).frame(width: 24)
                        VStack(alignment: .leading) {
                            Text(displayName(result.category.rawValue)).bold()
                            Text(tr("\(result.items.count) 项", "\(result.items.count) items")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(formatBytes(result.totalSize)).bold().monospacedDigit()
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset)
            }
            if !message.isEmpty {
                Divider()
                Text(message).font(.callout).padding(.horizontal, 16).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .confirmationDialog(tr("永久清空废纸篓？", "Permanently empty Trash?"), isPresented: $confirmEmpty, titleVisibility: .visible) {
            Button(tr("永久删除", "Delete Permanently"), role: .destructive) {
                Task.detached {
                    let outcome = Cleaner.emptyTrash()
                    await MainActor.run {
                        message = tr("已清空废纸篓，释放 \(formatBytes(outcome.freedBytes))", "Trash emptied. Recovered \(formatBytes(outcome.freedBytes))")
                            + (outcome.failedPaths.isEmpty ? "" : tr("，\(outcome.failedPaths.count) 项失败", ", \(outcome.failedPaths.count) failed"))
                        HistoryStore.shared.append(HistoryRecord(date: Date(), kind: "清理",
                            detail: tr("清空废纸篓", "Empty Trash"), bytes: outcome.freedBytes))
                        state.history = HistoryStore.shared.load()
                    }
                }
            }
            Button(tr("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("废纸篓中的文件将被永久删除，无法恢复。", "Items in Trash will be permanently deleted. This cannot be undone."))
        }
    }
}

struct Dashboard: View {
    @Binding var showDashboard: Bool
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    private var free: Int64 { preview ? 172_800_000_000 : state.snapshot.disk.free }
    private var total: Int64 { preview ? 500_000_000_000 : state.snapshot.disk.total }
    private var occupied: Double {
        total > 0 ? min(1, max(0, Double(total - free) / Double(total))) : 0
    }
    private var preview: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--cleaner-showcase")
        #else
        false
        #endif
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                storage
                status
                tools
            }
            .padding(26)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .background(Brand.panel(scheme), in: RoundedRectangle(cornerRadius: 16))
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            CleanerArtwork.mark.resizable().frame(width: 43, height: 43).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("存储概览", "Storage Overview")).font(.system(size: 29, weight: .bold))
                Text(tr("看清空间占用，再决定清理什么。", "See what takes up space before you clean."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                showDashboard = false
                state.runSmartScan()
            } label: {
                Label(tr("扫描可清理项目", "Scan for Cleanup"), systemImage: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.vertical, 9).padding(.horizontal, 12)
                    .background(Color(hex: 0x176b55), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(LiftStyle()).disabled(state.scanning || state.cleaning)
        }
    }

    private var storage: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label(tr("本机磁盘", "Local Storage"), systemImage: "internaldrive")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { state.section = .disk } label: {
                    Label(tr("查看磁盘", "Disk Details"), systemImage: "arrow.up.right")
                        .labelStyle(.titleAndIcon)
                }.buttonStyle(.plain).foregroundStyle(Color(hex: 0xa7dfc6))
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(total == 0 ? "—" : formatBytes(free)).font(.system(size: 39, weight: .semibold, design: .monospaced))
                    .lineLimit(1).minimumScaleFactor(0.65)
                Text(tr("可用", "available")).font(.subheadline).foregroundStyle(Color(hex: 0xc9ded3))
                Spacer()
            }
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(hex: 0xc5edba))
                    Capsule().fill(Color(hex: 0x5fa491)).frame(width: bar.size.width * occupied)
                }
            }.frame(height: 12)
            HStack {
                Label(tr("已用 \(formatBytes(max(0, total - free)))", "\(formatBytes(max(0, total - free))) used"), systemImage: "circle.fill")
                    .foregroundStyle(Color(hex: 0xc9ded3))
                Spacer()
                Text(tr("总容量 \(formatBytes(total))", "\(formatBytes(total)) total"))
                    .foregroundStyle(Color(hex: 0xc9ded3))
            }.font(.caption.monospacedDigit())
        }
        .padding(20)
        .foregroundStyle(.white)
        .background(Color(hex: 0x133931), in: RoundedRectangle(cornerRadius: 14))
    }

    private var status: some View {
        HStack(spacing: 13) {
            if state.scanning {
                ProgressView().controlSize(.small).accessibilityLabel(state.scanPhase)
            } else {
                Image(systemName: state.results.isEmpty ? "checkmark.shield" : "list.bullet.clipboard")
                    .font(.system(size: 20, weight: .medium)).foregroundStyle(Brand.primary)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(state.scanning ? tr("正在扫描", "Scanning")
                     : state.results.isEmpty ? tr("扫描只检查，不删除", "Scanning does not delete files")
                     : tr("发现 \(formatBytes(state.totalJunk)) 可清理项目", "\(formatBytes(state.totalJunk)) found for review"))
                    .font(.subheadline.weight(.semibold))
                Text(state.scanning ? state.scanPhase : tr("检查缓存、日志、废纸篓和开发残留。", "Checks caches, logs, Trash and developer files."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !state.scanning && !state.results.isEmpty {
                Button(tr("查看结果", "View Results")) { showDashboard = false }
                    .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 11)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 8))
    }

    private var tools: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tr("常用工具", "Quick Tools")).font(.headline).padding(.bottom, 6)
            tool(.apps, tr("应用管理", "Applications"), tr("卸载应用并检查残留", "Uninstall apps and review leftover files"), "square.stack")
            Divider()
            tool(.large, tr("大文件", "Large Files"), tr("找出占用空间最多的文件", "Find files using the most storage"), "doc.text.magnifyingglass")
            Divider()
            tool(.monitor, tr("系统监控", "System Monitor"), tr("查看 CPU、内存和磁盘", "View CPU, memory and disk activity"), "waveform.path")
        }
    }

    private func tool(_ target: AppSection, _ title: String, _ note: String, _ symbol: String) -> some View {
        Button { state.section = target } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Brand.primary).frame(width: 25)
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text(note).foregroundStyle(.secondary).font(.caption)
                Image(systemName: "chevron.right").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }.frame(minHeight: 35).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
