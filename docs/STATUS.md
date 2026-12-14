# Orbit 0.8.0 · 2026-12-14

已实现第 0–7 阶段的可运行主流程。仍需双端实机与发布前验证，不作为已完成全面验收的正式发行版。项目根目录的 README 记录构建和启动方法，docs/OPERATIONS.md 记录隐私、迁移和同步协议。

| 阶段 | 落地内容 | 验证边界 |
|---|---|---|
| 0 | 双平台工程、深色布局、路由、状态和三版 SQLite 迁移 | Windows 11 x64、VS 2022 17.14.16、Flutter 3.50.3、Dart 3.14.3 |
| 1 | 五类记录、草稿、图片、时间轴、筛选、足迹、汇总、演示、明文 ZIP 导出和回退 | 数据库和组件测试通过，Windows 窗口已启动，Android 原生选择器待真机 |
| 2 | 前台双向同步、核对码、设备确认、版本祖先、续传、撤销、加密备份、可选自托管 TLS 中继 | 本机两个实例回环传输和分片续传、并发修改和删除、加密往返通过。未部署中继 |
| 3 | 离线世界图、聚合、手动标点、Android 单次大致定位、GPX 分段导入与回放、地点照片 | 解析及离线地图渲染通过，未调用真实定位。在线地图和 3D 仅评估 |
| 4 | Windows 前台采样、选定 Git 仓库摘要、Android 主动使用时段导入和系统分享、UTC 去重 | 合成重叠区间通过，未抓取用户真实活动 |
| 5 | Markdown、双链、网页、PDF、本地问答、按次授权的模型请求 | 本地问题命中、删除后不命中通过。未提供凭据或向外部发送任何笔记 |
| 6 | 个人世界、可排序概览、回顾、口令胶囊、HTML 图文报告、照片回放与 GIF | 报告页渲染、合成图片与 GIF 编码通过。无后台通知，时间胶囊在应用内到期提示 |
| 7 | 独立加密库、备份和回退演练、构建与安装脚本、版本和隐私文档 | 口令开库、重开、加密附件和草稿通过。未签发正式安装包、未上架 |

## 复现与实测

在项目根目录 PowerShell 7 执行 .\tool\build.ps1 -Windows -Offline，或 .\tool\build.ps1 -Android -Offline -SkipTests。首次安装依赖去掉 -Offline。机器隔离的编译工具和缓存位于 D:\OrbitSDK，没有永久改 PATH 或开启开发者模式。Android 使用 JBR 21、SDK 35/36、NDK 28.2.13676358 和 Gradle 9.5.0，adb devices 未列出真机。Windows 不支持普通符号链接时用项目内目录联接。Windows 运行目录和 ZIP 已生成，交付目录的 orbit.exe 实际启动且窗口响应。桌面自动化接口超时，视觉复核使用 Flutter 渲染截图，不能代表 Android 真机。

- dart format --output=none --set-exit-if-changed lib test tool 通过，flutter analyze --no-pub 无问题。flutter test --no-pub -r expanded 全部 15 项通过。没有外部服务测试或对用户资料的测试。
- Windows 的 Flutter 测试使用系统 winsqlite3，成品随包 SQLite 3.50.4。合成 10,000 条记录，一轮批量写入 1,236 ms，读取两页 3 ms，交集搜索 12 ms。滚动至第 66 条成功，没有以此推断帧率。数值受并发编译影响。
- 布局检查覆盖 360×800、412×915、900×650、1440×900，412 和 900 的编辑与检索测试使用 1.4 倍文字。测试截图输出 build/screens。修正窄侧栏新建按钮折行。屏幕阅读器、输入法、低磁盘、强杀过程中断、真实多设备长时冲突、锁屏/待机恢复等测试仍待进行。

## 后续

优先在 Windows 和真实 Android 相互导入、配对和离线编辑，演练授权拒绝、附件缺失和退出重启。再按实际数据量优化大库快照与图片缓存，完成长期使用检查。保留现有用户数据和回退路径。

## 0.8.0 界面更新

概览加入星轨山湖插画、照片封面、五类快捷记录与七日统计动效。调整时间轴、记忆列表、桌面详情、导航和收藏反馈。界面依赖现有资料库，无新增表或联网请求。四种尺寸的 Flutter 渲染图保存在 previews，照片来自独立演示库。

本次静态分析和 15 项测试通过。dist/Orbit-0.8.0 包含 Windows x64 便携目录和 ZIP、Android 调试包以及 SHA256SUMS.txt。Windows 程序版本为 0.8.0+8，APK 版本为 0.8.0（8），通过 v2 签名校验。新版未做 Android 真机安装或双端联调。

## 0.7.0 产物记录

- dist/Orbit-Windows-x64/ 为实际启动的完整目录。dist/Orbit-Windows-x64.zip 为便携包，17,521,991 字节。
- dist/Orbit-Android-debug.apk 为成功执行 flutter build apk --debug --no-pub 得到的调试包，176,909,089 字节。apksigner verify 通过 v2 验证。aapt 核对到 dev.orbit.orbit 0.7.0+7，最低 API 24，目标 API 36，支持 arm64-v8a、armeabi-v7a、x86_64。无 Android 真机安装或双端实测。
- dist/SHA256SUMS.txt 保存两份产物的校验值。未开启采集、定位或调用外部模型，未使用个人资料作为测试样本。

构建备注：本机 Android 项目和 pub 缓存分盘，因此关闭 Kotlin 增量缓存。代理下载间歇发生 TLS 中断，本机隔离 Gradle 目录使用同一已校验 Flutter SDK 中的三种 Android Debug 引擎原生库，移除调试符号后按对应 engine.stamp 存为本地 Maven 缓存（D:\OrbitSDK\engine-maven，仓库配置在 D:\OrbitSDK\gradle\init.d\orbit.gradle，仅匹配 Orbit 项目）。其他环境走 Flutter 原始仓库即可。file_picker 10.3.10 存在后续 Flutter 版本切换内置 Kotlin 的迁移警告，当前锁定版本已构建成功。原生设备授权、GPS 替代服务可用性和系统分享行为仍须按实际手机确认。未测试自托管 TLS 中继和在线模型。
