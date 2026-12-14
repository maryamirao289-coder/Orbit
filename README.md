# Orbit · 轨迹 0.8.0

[桌面首次打开](docs/previews/welcome.png) · [桌面演示](docs/previews/1440.png) · [手机首次打开](docs/previews/welcome-mobile.png) · [手机演示](docs/previews/412.png)

概览封面使用资料库中最新的照片，无照片时显示星轨山湖插画。点日期下的记录数进入今天的时间轴，点照片标签查看原记录。五种快捷入口会预选类型，有草稿时优先恢复草稿。页面进入、收藏、侧栏和七日统计的动效跟随系统减少动画设置。

个人离线日记、技术笔记、旅行和支出记录工具。无需账号。Windows x64 和 Android 使用同一套 Flutter 代码。实际构建和验证范围见 [开发状态](docs/STATUS.md)。

## 使用

- Windows 解压 dist/Orbit-0.8.0/Orbit-Windows-x64.zip，保持同目录的 DLL 和 data 完整，打开 orbit.exe。也可在解压后的目录运行 .\install.ps1，脚本仅复制到当前用户的 Programs 目录并建立开始菜单快捷方式。已有安装时先关闭程序并另存旧程序目录。缺少运行库时需安装 Microsoft Visual C++ x64 运行库。
- Android 用调试包 dist/Orbit-0.8.0/Orbit-Android-debug.apk 做内部试用。仅在构建成功后才有此文件。调试签名不适合正式分发。更新签名前先备份，卸载会删除应用私有数据。
- 首次打开点「看看独立演示空间」。示例东京照片为 AI 合成，演示库不参与个人库统计。点击「退出演示」回到个人库。没有照片也能离线记录。
- Ctrl+N 新建，Ctrl+S 保存，Ctrl+K 搜索，Esc 关闭。编辑器自动写入草稿，离开后重新打开相同条目即可恢复，点「丢弃草稿」清除。技术笔记支持 Markdown 预览、围栏代码和 [[标题]] 或 [[UUID]] 链接。附件只作数据读取。
- 按记录当时的日期聚合。更改 UTC 偏移时保留输入的钟表时间。按 UTC 和 UUID 排序，跨时区旅行时当天分组可能分段。金额以整数存储，日元等不允许小数，货币不自动折算。删除后回收站可恢复，二次确认清除会删除无人引用的副本。
- 足迹可按地名、城市、国家或地区查看记录。离线世界可缩放、手动标记、选择聚合点。GPX 只连接同段 trkpt，按导入日建记录，原文件随附件保存。Android 11+ 可以请求一次系统大致定位，拒绝或定位不可用时手填。Windows 不自动定位。
- 「记忆」支持组合筛选，空格拆词取交集。原文问答先展示最多 15 条本地证据。付费服务非必需。模型可接本地回环 HTTP 或 HTTPS Chat Completions，逐次指定服务、模型和临时密钥。最多选择 5 条，敏感或私密标签不参与勾选。仅在确认预览后发送问题、标题、日期与摘录。模型生成的文字须对照原文，支出、次数和时长使用本地统计。
- 网页收藏只保存链接与手写摘录。PDF 保留原件，Windows 可用 PATH 上的 pdftotext，Android 15+ 使用系统 PDF 文本接口。最多提取前 100 页、20 万字符，不做 OCR。无提取器或无文本层仍可按文件名和手写摘要检索。
- 设置中可配置项目归档、生日、概览顺序、人生章节、目标、纪念物、睡眠、运动、情绪与精力。生日及报告草案只保存在本库。时间胶囊在到期后打开概览时提醒，明文模式不是保密手段。可另加口令封存正文，标题、日期可见，持有口令随时能解密。
- 年度报告按年选择内容，勾选、重写报告副本并保存，原文不变。导出为可编辑 HTML。每条采用首图，照片重新编码，地点与坐标默认不导出。检查正文、照片和标题中的敏感信息。支持本地回放和 2–24 张首图的 GIF 短片。只保存到你选择的位置，由你决定是否分享。

## 数据、备份和恢复

Windows 默认位于 %APPDATA%\dev.orbit\orbit，Android 位于应用私有 files 目录，实际路径见设置。个人库、演示库和恢复的每个库彼此独立。名称、图标入口见 lib/main.dart 和 tool/icon.ps1，原生应用标题位于 android/app/src/main/AndroidManifest.xml 和 windows/runner/main.cpp。

默认个人库为明文 SQLite 与附件，依赖操作系统用户隔离，无额外应用锁。独立加密库在内存中运行 SQLite，使用 AES-256-GCM 加密表快照和各附件，口令通过 PBKDF2-HMAC-SHA256 派生，随机盐，60 万轮。手动锁定或退出后需口令重开。关闭窗口前确认没有草稿写入失败提示。不会自动清除原个人库，复制到加密库后原库仍是明文。加密库不覆盖系统交换文件、截图、输入法、选择器缓存、原始文件及手动导出的明文。附件文件名为内容哈希，文件大小与时间可能可见。丢失口令没有后门，可通过独立口令备份恢复。不要把唯一一份重要数据只存在试用版中。

1. 设置 → 导出明文 ZIP 或口令加密备份。包含回收站、项目、标签、GPX、PDF 和图片，排除草稿、缓存、设备密钥、设备授权及本机偏好。明文 ZIP 使用 STORE、UTF-8 JSON、版本清单和 SHA-256，可用标准解压工具阅读，请勿重新打包。总包上限 128 MiB。校验和用于发现损坏，明文包不具备来源认证。
2. 从普通个人库的设置里选择 ZIP 或 .orbit。导入验证成功后切换到新建的**明文**个人库，原库保留在「切回保留的资料库」，恢复后需要重新配对。若对保密有要求，在可信设备及受保护磁盘上执行。加密备份不能替代设备存储保护。
3. 更换设备或卸载前，在另一份隔离库试恢复，核对条数、金额、时间、标签和照片。不要直接同步运行中的数据库。Windows 卸载时关闭应用，移除程序目录和快捷方式即可，资料目录另存。重要变更先备份。

更多设计、授权边界和同步协议见 [运行说明](docs/OPERATIONS.md)。

## 开发与构建

在项目根目录的 PowerShell 7 执行。新环境需 Flutter stable 3.50.3 / Dart 3.14.3、Git，Windows 需 VS 2022 C++ 桌面开发和 Windows SDK。Android 需 JDK 21、Android SDK 35 和 36、构建工具 36、NDK 28.2.13676358 与合法接受的 SDK 许可。依赖锁定在 pubspec.lock。无代码生成步骤。初次构建需要联网下载公开依赖，使用时可离线。

~~~powershell
Set-Location C:\Users\25526\Desktop\Orbit
.\tool\build.ps1 -Windows
.\tool\build.ps1 -Android -SkipTests
# 已缓存 Dart 依赖时可加 -Offline，Gradle 和 CMake 仍需各自的缓存
~~~

脚本自动使用此机 D:\OrbitSDK 内的本地工具链，不改全局 PATH。其他电脑可将 flutter 加入当前会话的 PATH 并设置 JAVA_HOME、ANDROID_HOME。没有符号链接权限时脚本会尝试为已解析的插件创建项目内目录联接。若更换依赖缓存位置，请在新工作区重新构建。

~~~powershell
# 本机手动调试，先在项目根目录执行
$env:Path = "D:\OrbitSDK\flutter\bin;D:\Software\ANDROID APK\jbr\bin;$env:Path"
$env:PUB_CACHE = 'D:\OrbitSDK\pub'
$env:JAVA_HOME = 'D:\Software\ANDROID APK\jbr'
$env:ANDROID_HOME = 'D:\OrbitSDK\android-sdk'
$env:GRADLE_USER_HOME = 'D:\OrbitSDK\gradle'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
flutter doctor -v
flutter devices
dart format --output=none --set-exit-if-changed lib test tool
flutter analyze --no-pub
flutter test --no-pub -r expanded
flutter test --no-pub --dart-define=SHOTS=true test/render_test.dart
flutter run --no-pub -d windows
# 设备已在手机上授权 USB 调试后，用实际设备 ID 替换
flutter run --no-pub -d <设备ID>
flutter build windows --no-pub
flutter build apk --debug --no-pub
~~~

直接构建输出位于 build/windows/x64/runner/Release 及 build/app/outputs/flutter-apk。脚本另在 dist/Orbit-0.8.0 整理便携包。不要提交 APK、构建缓存、个人资料或签名密钥。

## 三分钟验收

1. 从概览进入演示空间，查看分币种支出，点当天柱形或东京地点进入记录。到记忆搜索「fdcan 实验室」，编辑日期到昨天，检查概览数字随之变化。
2. 进入详情移入回收站，去设置恢复。退出演示后个人空间不应出现样例。新建一条自己的测试笔记，添加照片，按 Ctrl+S。关闭重开，检查正文和图片。
3. 在设置导出一份加密备份，重新选择它并恢复到新的个人库。检查附件后从设置切回原库。需要做双端验收时，在同一网络的两端打开同步页，核对一致的六位码后连接。

## 版本说明

0.7.0 整合离线记录、手动迁移、前台同步、足迹地图、数字档案、可选问答、个人世界和独立加密库。数据升级走 v1 → v2 → v3 事务迁移。没有正式发布签名。发布前检查进度见 docs/STATUS.md。
