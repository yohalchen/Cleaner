# Cleaner

完全自主开发的原生 macOS 清理应用。Swift + SwiftUI + AppKit，Apple Silicon 优先，
离线运行，不依赖第三方账号、订阅、激活或授权服务器，不收集任何数据。

- 应用名：Cleaner（文件 `Cleaner.app`，主程序 `YohalCleaner`；2026-12-19 由「九天自研」改名）
- Bundle ID：`cn.yohal.Cleaner`，版本 1.1.0 (Build 2)，开发者 Yohal
- URL Scheme：`Cleaner-Yohal` / `Cleaner-Yohal-site` / `Cleaner-YohalActions`
- 后台助手：`cn.yohal.Cleaner.Agent`（ServiceManagement + XPC）
- Finder 扩展：`cn.yohal.Cleaner.FinderSync`
- 官网：https://yohal.cn/software/cleaner ；联系客服：7796050@gmail.com（侧边栏底部链接）

## 架构

| 目录 | 内容 |
| --- | --- |
| `Core/` | 与界面无关的核心逻辑：扫描、清理、应用清单、登录项解析、系统监控、历史记录 |
| `App/` | SwiftUI 界面：侧边栏导航、智能扫描、大文件、重复文件、磁盘可视化、卸载、登录项、监控、维护、隐私、历史、设置、菜单栏 |
| `Agent/` | 后台助手源码与 LaunchAgent plist |
| `FinderSync/` | Finder 同步扩展源码 |
| `Tests/` | 核心逻辑单元测试（隔离临时目录，不触碰真实数据） |
| `YohalCleaner.xcodeproj` | Xcode 工程（4 个 target：应用、助手、Finder 扩展、单元测试） |

核心原则：清理默认移入废纸篓并需界面确认；文件粉碎单独确认并提示 SSD/APFS 覆写局限；
管理员任务走系统标准授权对话框；不关闭 SIP、不绕过权限。

## 构建与安装

```sh
./build.sh    # 编译 + 单元测试，产物 build/Cleaner.app（本地 ad-hoc 签名）

```

构建完成后可退出旧版，再将 `build/Cleaner.app` 拖入“应用程序”。

正式发布签名/公证单独处理（需 Developer ID）。

## 功能

智能扫描（应用缓存/系统垃圾/日志/废纸篓/开发残留/浏览器缓存）、系统垃圾清理、
大文件与旧文件分析、重复文件检测（SHA-256）、磁盘空间可视化、应用卸载与残留检测、隐藏组件卸载（不在 /Applications 中的组件，如 Microsoft AutoUpdate、
Google Software Update：清单式检测 + 扫描 Application Support 自动发现，列清全部文件，
系统级经管理员授权删除、用户级移入废纸篓）、
登录项/后台项目查看、CPU/内存/磁盘/网络监控与菜单栏监控、系统维护（DNS、内存、字体缓存、
Time Machine 快照查看）、隐私管理、文件粉碎、Finder 扩展、完成通知、扫描历史、偏好设置、
深浅色模式、简体中文。

验收状态见 `docs/验收清单.md`，开发进度见 `HANDOFF.md`。

## 当前状态（2026-12-19）

已编译、10 个单元测试通过、ad-hoc 签名验证通过，并安装到 `/Applications/Cleaner.app`；
真机智能扫描发现可清理 3.1 GB。2026-12-19 改名为 Cleaner，侧边栏底部新增官网/联系客服链接，
卸载页新增「隐藏组件」分段。2026-12-19 13:33 真机验证（构建 BUILD_EXIT=0、Git 8456fa2、覆盖安装后启动截图）：显示名 Cleaner，侧边栏底部磁盘容量上方有官网/联系客服链接；卸载页应用程序 42 项、隐藏组件 16 项，Microsoft AutoUpdate 4.86（11.2 MB，系统级，将删 8 项）可见，未实际卸载。
构建：`bash run.command`（内部执行 `build.command`：编译+测试+Git提交+覆盖安装）。

## 开源协议

本项目自研源代码采用 [MIT License](LICENSE) 授权。
