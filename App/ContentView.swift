import SwiftUI

struct ContentView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme

    @State private var showDashboard = false

    var body: some View {
        VStack(spacing: 0) {
            Text(displayName(state.section.rawValue)).font(.headline).foregroundStyle(.primary)
                .frame(maxWidth: .infinity).frame(height: 48)
                .overlay(alignment: .trailing) {
                    Menu {
                        Button(tr("关于 Cleaner", "About Cleaner")) { state.showAbout = true }
                        SettingsLink { Text(tr("设置…", "Settings…")) }
                        Divider()
                        Link(tr("官网", "Website"), destination: URL(string: "https://yohal.cn/software/cleaner")!)
                        Link(tr("联系客服", "Contact Support"), destination: URL(string: "mailto:7796050@gmail.com")!)
                        Text("Developer By Yohal.cn")
                    } label: {
                        Image(systemName: "line.3.horizontal").font(.system(size: 17, weight: .semibold)).frame(width: 32, height: 28).contentShape(Rectangle())
                    }.menuStyle(.borderlessButton).buttonStyle(.plain).focusEffectDisabled().accessibilityLabel(tr("更多选项", "More Options")).menuIndicator(.hidden).fixedSize()
                        .padding(.trailing, 24)
                }
            HStack(spacing: 0) {
                VStack(spacing: 2) {
                    ForEach(AppSection.allCases) { item in
                        if item == .history { Spacer(minLength: 4) }
                        Button { state.section = item } label: {
                            HStack(spacing: 9) {
                                Group {
                                    if item == .smart {
                                        CleanerArtwork.mark.resizable().frame(width: 23, height: 23)
                                    } else {
                                        Image(systemName: item.icon).font(.system(size: 15, weight: .medium))
                                    }
                                }.frame(width: 24)
                                Text(item == .smart ? tr("概览", "Overview") : displayName(item.rawValue))
                                    .font(.system(size: 13, weight: state.section == item ? .semibold : .regular))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(state.section == item ? Brand.primary : Color.secondary)
                            .padding(.horizontal, 9)
                            .frame(height: 38)
                            .background(Brand.primary.opacity(state.section == item ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }.buttonStyle(LiftStyle()).help(displayName(item.rawValue)).accessibilityLabel(displayName(item.rawValue))
                            .accessibilityAddTraits(state.section == item ? .isSelected : [])
                    }
                }.padding(.horizontal, 11).padding(.bottom, 20).frame(width: 148)
                Group {
                    if state.section == .smart && (showDashboard || state.results.isEmpty || state.scanning) {
                        Dashboard(showDashboard: $showDashboard).padding(.bottom, 20)
                    } else {
                        detail
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .scrollContentBackground(.hidden)
                            .background(Brand.panel(scheme))
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.2)))
                            .padding(.bottom, 20)
                    }
                }.padding(.trailing, 22)
            }
        }
        .onChange(of: state.scanning) { _, scanning in
            if scanning { showDashboard = false }
        }
        .tint(Brand.primary)
        .background(Brand.sky.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: .top)
        .alert(tr("关于Cleaner", "About Cleaner"), isPresented: $state.showAbout) {
            Button(tr("好", "OK"), role: .cancel) {}
        } message: {
            Text(tr("Cleaner \(Brand.version)\n开发者：Yohal\nCopyright © 2026 Yohal. All rights reserved.\n完全离线运行，不收集任何数据。", "Cleaner \(Brand.version)\nDeveloper: Yohal\nCopyright © 2026 Yohal. All rights reserved.\nWorks offline. No data collected."))
        }
    }

    @ViewBuilder private var detail: some View {
        switch state.section {
        case .smart: SmartScanView(showDashboard: $showDashboard)
        case .junk: JunkView()
        case .large: LargeFilesView()
        case .duplicates: DuplicatesView()
        case .disk: DiskView()
        case .apps: AppsView()
        case .loginItems: LoginItemsView()
        case .monitor: MonitorView()
        case .maintenance: MaintenanceView()
        case .privacy: PrivacyView()
        case .history: HistoryView()
        }
    }
}

struct LiftStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(hovering ? 0.075 : 0)
            .scaleEffect(reduceMotion ? 1 : configuration.isPressed ? 0.97 : hovering ? 1.012 : 1)
            .animation(.easeOut(duration: 0.14), value: hovering)
            .onHover { hovering = $0 }
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 44)).foregroundStyle(.tertiary)
            Text(title).font(.title3).bold()
            Text(message).font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

struct ConfirmTrashModifier: ViewModifier {
    @Binding var presented: Bool
    let count: Int
    let bytes: Int64
    let action: () -> Void
    func body(content: Content) -> some View {
        content.confirmationDialog(tr("将 \(count) 项（\(formatBytes(bytes))）移到废纸篓？", "Move \(count) items (\(formatBytes(bytes))) to Trash?"),
                                   isPresented: $presented, titleVisibility: .visible) {
            Button(tr("移到废纸篓", "Move to Trash"), role: .destructive, action: action)
            Button(tr("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("移到废纸篓后仍可恢复；清空废纸篓后才真正释放空间。", "You can restore these items until you empty Trash to free up space."))
        }
    }
}

struct ScanPrompt: View {
    let icon: String
    let title: String
    let explanation: String
    let completed: Bool
    let action: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: icon).font(.system(size: 52, weight: .medium))
                .foregroundStyle(.white)

                .frame(width: 112, height: 112)
                .background(Brand.gradient, in: RoundedRectangle(cornerRadius: 34))
                .overlay(RoundedRectangle(cornerRadius: 34).strokeBorder(.white.opacity(0.42),lineWidth: 2))

                .padding(.bottom, 14)
            Text(completed ? tr("未找到匹配项目", "No matching items found") : title).font(.system(size: 28, weight: .bold))
            Text(explanation).font(.system(size: 15)).multilineTextAlignment(.center)
                .lineSpacing(5).foregroundStyle(.primary.opacity(0.78)).frame(maxWidth: 520)
            Button(action: action) {
                Label(completed ? tr("重新扫描", "Scan Again") : tr("开始扫描", "Start Scan"), systemImage: "magnifyingglass")
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .frame(minWidth: 164, minHeight: 48)
                    .background(Brand.gradient, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.4)))

                    .contentShape(Capsule())
            }.buttonStyle(LiftStyle()).padding(.top, 12)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
