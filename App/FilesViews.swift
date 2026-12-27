import SwiftUI
import Charts
import AppKit

struct LargeFilesView: View {
    @EnvironmentObject var state: AppState
    @State private var onlyOld = false
    @State private var selected: Set<String> = []
    @State private var confirm = false

    private var shown: [LargeFile] {
        onlyOld ? state.largeFiles.filter(\.isOld) : state.largeFiles
    }

    var body: some View {
        VStack(spacing: 0) {
            if !state.largeFiles.isEmpty {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("大文件分析", "Large Files")).font(.title2).bold()
                        Text(tr("扫描文稿、下载、桌面、影片、音乐、图片中 ≥ 100 MB 的文件。", "Find files of 100 MB or larger in your personal folders."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle(tr("仅旧文件（半年未修改）", "Unmodified for 6 months"), isOn: $onlyOld)
                    Button(role: .destructive) { confirm = true } label: {
                        Label(tr("移入废纸篓（\(selected.count)）", "Move to Trash (\(selected.count))"), systemImage: "trash")
                    }
                    .disabled(selected.isEmpty)
                    Button { selected.removeAll(); state.scanLargeFiles() } label: {
                        Label(state.largeScanning ? tr("扫描中…", "Scanning…") : tr("重新扫描", "Scan Again"), systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent).tint(Brand.primary)
                    .disabled(state.largeScanning)
                }
                .padding(18)
                Divider()
            }
            if state.largeScanning {
                VStack(spacing: 14) { ProgressView().controlSize(.large); Text(tr("正在扫描大文件…", "Scanning for large files…")).foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shown.isEmpty {
                if !state.largeFiles.isEmpty {
                    EmptyStateView(icon: "line.3.horizontal.decrease.circle", title: tr("没有符合筛选条件的文件", "No files match the filter"), message: tr("关闭旧文件筛选以查看全部结果。", "Turn off the age filter to see all results."))
                } else {
                    ScanPrompt(icon: "doc.text.magnifyingglass", title: tr("大文件分析", "Large Files"),
                               explanation: tr("查找文稿、下载、桌面、影片、音乐和图片中至少 100 MB 的文件。", "Find files of 100 MB or larger in Documents, Downloads, Desktop, Movies, Music and Pictures."),
                               completed: state.largeScanned) { state.scanLargeFiles() }
                }
            } else {
                List(shown) { file in
                    HStack(spacing: 10) {
                        Toggle("", isOn: Binding(get: { selected.contains(file.path) },
                            set: { on in if on { selected.insert(file.path) } else { selected.remove(file.path) } }))
                            .labelsHidden()
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(file.name).lineLimit(1)
                                if file.isOld {
                                    Text(tr("旧文件", "Old")).font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Color.orange.opacity(0.2), in: Capsule())
                                }
                            }
                            Text(file.path).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if let m = file.modified {
                            Text(m.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Text(formatBytes(file.size)).bold().monospacedDigit()
                        Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: file.path)]) } label: {
                            Image(systemName: "folder")
                        }.buttonStyle(.borderless).help(tr("在访达中显示", "Show in Finder"))
                    }
                }
                .listStyle(.inset)
            }
        }
        .modifier(ConfirmTrashModifier(presented: $confirm, count: selected.count,
            bytes: state.largeFiles.filter { selected.contains($0.path) }.reduce(0) { $0 + $1.size }) {
            let paths = Array(selected)
            Task.detached {
                _ = Cleaner.trash(paths: paths)
                await MainActor.run {
                    state.largeFiles.removeAll { selected.contains($0.path) }
                    selected = []
                }
            }
        })
    }
}

struct DuplicatesView: View {
    @EnvironmentObject var state: AppState
    @State private var keepSelection: [String: String] = [:]  // hash -> 保留路径
    @State private var confirm = false

    private var toRemove: [String] {
        state.duplicateGroups.flatMap { group in
            let keep = keepSelection[group.hash] ?? group.files.first
            return group.files.filter { $0 != keep }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !state.duplicateGroups.isEmpty {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("重复文件", "Duplicate Files")).font(.title2).bold()
                        Text(tr("按大小分组并以 SHA-256 全文哈希确认，扫描文稿、下载、桌面、图片中 ≥ 1 MB 的文件。", "Compare files of 1 MB or larger by size and SHA-256 hash."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(role: .destructive) { confirm = true } label: {
                        Label(tr("清理副本（\(toRemove.count)）", "Remove Copies (\(toRemove.count))"), systemImage: "trash")
                    }
                    .disabled(toRemove.isEmpty)
                    Button { keepSelection.removeAll(); state.scanDuplicates() } label: {
                        Label(state.dupScanning ? tr("检测中…", "Checking…") : tr("重新扫描", "Scan Again"), systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent).tint(Brand.primary)
                    .disabled(state.dupScanning)
                }
                .padding(18)
                Divider()
            }
            if state.dupScanning {
                VStack(spacing: 14) { ProgressView().controlSize(.large); Text(tr("正在计算文件哈希…", "Comparing file hashes…")).foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if state.duplicateGroups.isEmpty {
                ScanPrompt(icon: "square.on.square.fill", title: tr("重复文件", "Duplicate Files"),
                           explanation: tr("对比文稿、下载、桌面和图片中至少 1 MB 的文件，找出内容相同的副本。", "Find identical files of 1 MB or larger in Documents, Downloads, Desktop and Pictures."),
                           completed: state.dupScanned) { state.scanDuplicates() }
            } else {
                List {
                    ForEach(state.duplicateGroups) { group in
                        Section {
                            ForEach(group.files, id: \.self) { path in
                                HStack(spacing: 10) {
                                    let keep = (keepSelection[group.hash] ?? group.files.first) == path
                                    Button {
                                        keepSelection[group.hash] = path
                                    } label: {
                                        Image(systemName: keep ? "largecircle.fill.circle" : "circle")
                                            .foregroundStyle(keep ? Brand.primary : .secondary)
                                    }
                                    .buttonStyle(.borderless)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text((path as NSString).lastPathComponent).lineLimit(1)
                                        Text(path).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    if keep { Text(tr("保留", "Keep")).font(.caption).foregroundStyle(Brand.primary) }
                                }
                            }
                        } header: {
                            HStack {
                                Text(tr("\(group.files.count) 份相同文件 · 每份 \(formatBytes(group.sizeEach))", "\(group.files.count) identical files · \(formatBytes(group.sizeEach)) each"))
                                Spacer()
                                Text(tr("可释放 \(formatBytes(group.wasted))", "Recover \(formatBytes(group.wasted))")).bold()
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .modifier(ConfirmTrashModifier(presented: $confirm, count: toRemove.count,
            bytes: state.duplicateGroups.reduce(0) { $0 + $1.wasted }) {
            let paths = toRemove
            Task.detached {
                _ = Cleaner.trash(paths: paths)
                await MainActor.run { state.scanDuplicates() }
            }
        })
    }
}

struct DiskView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("磁盘空间", "Disk Space")).font(.title2).bold()
                        Text(tr("启动磁盘与用户目录占用可视化。", "Storage on your startup disk and in your home folder.")).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { state.scanDiskFolders() } label: {
                        Label(state.diskScanning ? tr("统计中…", "Calculating…") : tr("统计目录", "Analyze Folders"), systemImage: "chart.pie")
                    }
                    .buttonStyle(.borderedProminent).tint(Brand.primary)
                    .disabled(state.diskScanning)
                }

                let disk = state.snapshot.disk
                HStack(spacing: 28) {
                    Chart {
                        SectorMark(angle: .value(tr("已用", "Used"), Double(disk.used)),
                                   innerRadius: .ratio(0.62), angularInset: 1.5)
                            .foregroundStyle(Brand.primary)
                        SectorMark(angle: .value(tr("可用", "Available"), Double(disk.free)),
                                   innerRadius: .ratio(0.62), angularInset: 1.5)
                            .foregroundStyle(Color.gray.opacity(0.25))
                    }
                    .frame(width: 220, height: 220)
                    .chartLegend(.hidden)
                    .overlay {
                        VStack(spacing: 0) {
                            Text("\(Int(disk.usedFraction * 100))%").font(.title).bold()
                            Text(tr("已使用", "Used")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        legend(color: Brand.primary, label: tr("已用", "Used"), value: disk.used)
                        legend(color: .gray.opacity(0.4), label: tr("可用", "Available"), value: disk.free)
                        Divider()
                        HStack { Text(tr("总容量", "Capacity")); Spacer(); Text(formatBytes(disk.total)).bold() }
                    }
                    .frame(width: 260)
                    Spacer()
                }
                .padding(18)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))

                if state.diskScanning {
                    HStack { ProgressView(); Text(tr("正在统计各目录大小，可能需要一会儿…", "Calculating folder sizes. This may take a moment…")).foregroundStyle(.secondary) }
                } else if !state.folderSizes.isEmpty {
                    Text(tr("用户目录占用", "Home Folder Usage")).font(.headline)
                    let maxSize = state.folderSizes.map(\.size).max() ?? 1
                    VStack(spacing: 10) {
                        ForEach(state.folderSizes, id: \.name) { entry in
                            HStack(spacing: 12) {
                                Text(entry.name).frame(width: 110, alignment: .leading)
                                GeometryReader { geo in
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(LinearGradient(colors: [Brand.primary, Brand.primaryLight],
                                                             startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(4, geo.size.width * CGFloat(entry.size) / CGFloat(maxSize)),
                                               height: 14)
                                }
                                .frame(height: 14)
                                Text(formatBytes(entry.size)).monospacedDigit()
                                    .frame(width: 90, alignment: .trailing)
                            }
                        }
                    }
                    .padding(18)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
                } else {
                    Text(tr("点击「统计目录」查看文稿、下载、资源库等目录分别占用多少。", "Click Analyze Folders to see how much space each folder uses."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(22)
        }
    }

    private func legend(color: Color, label: String, value: Int64) -> some View {
        HStack {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(label)
            Spacer()
            Text(formatBytes(value)).bold().monospacedDigit()
        }
    }
}
