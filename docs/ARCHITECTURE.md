# ReadVibe 项目文件详解

ReadVibe 是一款 Flutter 编写的 Android 本地离线阅读器，支持 TXT、EPUB、MOBI、AZW、AZW3、PDF、DOCX、DOC 八种格式。本文按目录顺序逐一说明仓库内每个文件的用途，供导航与协作参考。构建缓存、IDE 配置等本地生成物不在收录范围内。功能与参数以当前代码实现为准。

## 项目分层总览

```
lib/
  main.dart            应用入口与路由
  screens/             三个全屏页面（书架、文字阅读、PDF 阅读）
  screens/reader/      文字阅读的排版、分页与选区子组件
  controllers/         阅读相关状态编排
  widgets/             可复用界面组件
  services/            解析、存储、备份、平台通道等业务服务
  services/epub/       EPUB 解包、CSS、导航与媒体存储子模块
  services/mobi/       Kindle（MOBI/AZW/AZW3/PalmDOC）二进制与压缩解析子模块
  services/storage/    存储层的独立子模块
  repositories/        持久化接口契约
  models/              纯数据模型
  theme/               颜色、间距与动效设计系统
android/               Android 工程与原生能力
tool/                  工具脚本
docs/、design/、assets/  文档、图标源文件与静态资源
```

依赖方向整体为 screens → controllers/widgets → services → repositories(接口) → models，数据与领域层禁止反向引用页面与组件。

---

## 根目录文件

| 文件 | 作用 |
|---|---|
| `pubspec.yaml` | 项目清单。声明包名、公开版本和 Android 内部构建号、Dart 约束、运行依赖、开发依赖、字体和其他打包资源。 |
| `pubspec.lock` | 依赖解析结果快照，锁定每个依赖包的确切版本，保证构建可复现。 |
| `analysis_options.yaml` | Dart 静态分析配置。启用 `flutter_lints` 推荐规则集，未额外增删规则。 |
| `AGENTS.md` | AI 协作约定。描述项目入口目录、工作原则、版本递增规则，以及用 VS Code 的 Android 模拟器确认改动。 |
| `README.md` | 项目介绍。涵盖功能概览、安装与导入方式、隐私保护承诺。 |
| `.gitignore` | Git 忽略规则，排除构建产物与本地配置。 |
| `.metadata` | Flutter 工具记录的工程元数据（平台、模板版本），由 `flutter` 命令维护，勿手工编辑。 |
| `.flutter-plugins-dependencies` | Flutter 自动生成的插件依赖清单，列出各平台的插件注册信息。 |

---

## .github/workflows/

| 文件 | 作用 |
|---|---|
| `flutter.yml` | GitHub Actions 工作流配置。 |

---

## android/

| 文件 | 作用 |
|---|---|
| `build.gradle.kts` | Android 根构建脚本。配置 Google/Maven 仓库，并把全部构建输出重定向到项目根目录的 `build/`；所有子工程依赖 `:app` 的评估结果。 |
| `settings.gradle.kts` | Gradle 设置。读取 `local.properties` 中的 Flutter SDK 路径，声明 AGP 9.0.1 与 Kotlin 2.3.20 插件版本，仅包含 `:app` 子工程。 |
| `gradle.properties` | Gradle JVM 参数（8G 堆、4G 元空间），启用 AndroidX，关闭 Kotlin 增量编译，保留 Flutter 模板的 `newDsl=false` 与 `builtInKotlin=false` 兼容标记。 |
| `gradlew`、`gradlew.bat` | Linux/macOS 与 Windows 平台的 Gradle Wrapper 启动脚本。 |
| `key.properties` | 本地私密配置，保存正式 release 签名的密钥库路径与口令，不入库。 |
| `local.properties` | 本机 Android SDK 与 Flutter SDK 路径，自动生成。 |
| `gradle/wrapper/gradle-wrapper.jar` | Gradle Wrapper 可执行 jar。 |
| `gradle/wrapper/gradle-wrapper.properties` | Wrapper 版本声明（Gradle 9.1.0）。 |

## android/app/

| 文件 | 作用 |
|---|---|
| `build.gradle.kts` | 应用模块构建脚本。命名空间 `com.readvibe.app`，minSdk 26；release 构建强制要求 `key.properties` 正式签名并拒绝回退 debug 签名，开启 R8 混淆与资源收缩；依赖 Apache POI（旧版 DOC 解析）、PDFBox-Android（PDF 分析）与 ML Kit 中文 OCR（扫描件识别，模型随包离线内置）。 |
| `proguard-rules.pro` | R8 保留规则。忽略 POI 的桌面 AWT 可选依赖与 log4j 的可选 findbugs/OSGi/bnd 注解、PDFBox 的可选 JP2 解码器告警，保证旧版 DOC 解析在 Android 上可编译。 |
| `readvibe-release.jks` | 本地正式签名密钥库，属私密材料。 |

## android/app/src/main/

| 文件 | 作用 |
|---|---|
| `AndroidManifest.xml` | 主清单。声明 `INTERNET`、`REQUEST_INSTALL_PACKAGES`、`USE_BIOMETRIC` 与按需申请的 `MANAGE_EXTERNAL_STORAGE`（仅在用户主动切换“应用内自选目录（高级）”时跳转系统设置授权）四项权限，分别用于联网检查更新、应用内安装更新包、隐私书架生物验证与高级模式本地目录守护；注册不导出的 FileProvider（授权 `${applicationId}.updates`，范围见 `xml/update_paths.xml`）把下载好的安装包临时授权给系统安装程序；MainActivity 以 `singleTop` 启动，注册两组 ACTION_VIEW intent-filter 实现外部“用其他应用打开”；`<queries>` 中显式列出允许的六个 AI 翻译应用、两个浏览器包名以及系统 `OPEN_DOCUMENT_TREE` 守护目录授权查询。 |
| `java/.../GeneratedPluginRegistrant.java` | Flutter 自动生成的插件注册类，勿手工编辑。 |

## android/app/src/main/kotlin/com/readvibe/app/（原生代码）

| 文件 | 作用 |
|---|---|
| `MainActivity.kt` | 精简原生宿主 Activity。负责注册并释放各独立 Handler（`ReaderWindowHandler`、`ReaderErgonomicsHandler`、`BiometricHandler`、`MotionHandler`、`AppUpdateHandler`、`BookExportHandler`、`PdfChannelHandler`、`IncomingFileHandler`、`BookPickerHandler`、`DocExtractorHandler`、`SystemTextActionHandler`、`StorageVaultHandler`），转发硬件按键 `dispatchKeyEvent` 与生命周期回调（`onPause`、`onResume`、`onNewIntent`、`onActivityResult`、`onDestroy`）。 |
| `ReaderErgonomicsHandler.kt` | 阅读人体工学通道 `reader_ergonomics`。封装单窗口阅读亮度覆写与退出恢复、离线本机电量与充电态读取，以及阅读态硬件音量键静默拦截（含 180 ms 节流与完整 DOWN/UP 消费防系统音量条弹出）。 |
| `IncomingFileHandler.kt` | 外部文件接收通道 `incoming_file`。串行消费外部 ACTION_VIEW 文件、解析显示名并复制到应用私有缓存，提供 `hasPending` 供冷启动恢复决策避让。 |
| `BookPickerHandler.kt` | 系统文件选择通道 `book_picker`。封装 SAF 选择（`pickBooks` 启用 `ACTION_OPEN_DOCUMENT` 与 `Intent.EXTRA_ALLOW_MULTIPLE` 多选导入，另有单选 `pickFont` 与 `pickBackup`）；复制走独立线程池，切回前台若请求悬着按取消作答，连续卡顿超时结束并清理未完成调度。 |
| `StorageVaultHandler.kt` | 防卸载双模式本地守护通道 `storage_vault`。既封装默认零权限 SAF（`ACTION_OPEN_DOCUMENT_TREE`，初始 `EXTRA_INITIAL_URI` 直达 `Documents` 避开根目录限制，并在 `onPause`/`onResume` 1500 ms 宽限后清理取消/弃选挂起态），也提供可选“应用内自选目录（高级）”后端（`allFilesAccessStatus`、`requestAllFilesAccess`、`listLocalDirectories`、`createLocalDirectory`、`bindLocalDirectory`）。`content://` 与 `file://` 双后端统一执行严格路径白名单、64 KB 有界流式读写、`.tmp` 原子替换防 `(1)` 重名副本、空间配额、128 MB 写入缓冲余量及 256 MB 设备最小余量校验。 |
| `DocExtractorHandler.kt` | 旧版 Word 提取通道 `document_parser`。经单线程执行器在后台调用 Apache POI 提取 `.doc` 正文纯文本。 |
| `SystemTextActionHandler.kt` | 系统划词动作通道 `system_text_actions`。查询已安装并符合 AI 翻译与浏览器白名单的应用，使用显式组件启动防劫持。 |
| `ReaderWindowHandler.kt` | 阅读窗口通道 `reader_window`。通过 AndroidX Insets API 维持 edge-to-edge 并单独控制状态栏显隐、回报挖孔与系统栏安全区、以 `FLAG_KEEP_SCREEN_ON` 取代 `wakelock_plus` 维持屏幕常亮、通过 `setOrientationLock` 桥接睡前屏幕方向锁定（`auto`/`portrait`/`landscape`），并动态开关 `WindowManager.LayoutParams.FLAG_SECURE` 屏蔽截屏、录屏及多任务缩略图。 |
| `BookImportProbe.kt` | 选书前的轻量嗅探。只读 SAF 文件的头部与 ZIP 中央目录判别类型，安装包在复制前即被拒，复制时按字节回报进度供上层判断是否仍在推进。 |
| `AppUpdateHandler.kt` | 更新与版本通道 `app_update`。提供已安装版本 `appVersion` 查询（取代 `package_info_plus`），并在后台执行器完成安装包校验：须位于更新缓存目录、包名与版本名一致、构建号高于当前版本、签名相同；通过后按需引导开启未知来源安装权限，或经 FileProvider 授权调起系统安装程序，校验期间重复调用返回 `UPDATE_BUSY`。 |
| `BiometricHandler.kt` | 隐私书架的生物验证与时钟通道 `biometric`。`capabilities` 返回指纹与人脸硬件状态；`authenticate` 调起框架自带 `BiometricPrompt`（Android 11 起接受二类生物信息），点“使用密码”返回 `fallback`，串行受理验证；`clock` 返回单调运行时间、开机计数与墙钟毫秒，供 PIN 锁定倒计时校验。 |
| `MotionHandler.kt` | 动效通道 `motion`。`setHighRefreshRate` 在画面运动期间把窗口的首选显示模式设为当前分辨率下刷新率最高的一档，运动结束后改回无偏好，让系统在画面静止时降到空闲刷新率；系统省电模式开启时不发出请求。`isPowerSaveMode` 返回省电模式状态，`ACTION_POWER_SAVE_MODE_CHANGED` 广播到达时以 `powerSaveModeChanged` 通知 Dart 端。 |
| `BookExportHandler.kt` | 导出通道 `book_export`。把应用私有暂存文件、PNG 金句卡片与 Markdown 笔记写入用户经系统界面选定的位置；支持自定义 MIME 类型与缓存前缀白名单，单次导出串行，重复调用返回 `EXPORT_BUSY`。 |
| `BackgroundTaskRunner.kt` | 通用后台任务边界。把工作提交到 worker 执行器、把成功与异常回传到 UI 执行器，支持 isActive 开关在销毁后抑制排队任务与迟到回调。 |
| `PdfChannelHandler.kt` | PDF 通道适配层。解析方法调用为不可变 `PdfRequest`，按操作类型分发到渲染或分析两个单线程池，`InvalidPasswordException` 统一映射为 `PDF_PASSWORD_REQUIRED` 错误码；自身不含文档逻辑。 |
| `PdfRequest.kt` | PDF 通道的类型定义。`PdfOperation` 枚举标注每个方法是否为分析类、是否修改文档（含 `PAGE_TEXT` 单页文字层提取）；`PdfRequest` 为纯数据载体，可安全跨线程传递。 |
| `PdfDocumentEngine.kt` | PDF 文档引擎（核心）。持有 PDFBox 与 Android PdfRenderer 双会话缓存、读写锁与无锁懒加载 ML Kit 中文识别器；实现页数、LIFO 优先级页面渲染（按纵横比限制高度并缓存签名键）、正文有效区探测（`detectPageContentBounds` 供自动裁白边使用）、高分局部区域切片渲染（`renderPageRegion`）、可协作取消的全文搜索、单页文字层提取、保留父级标题的大纲读取、批注读取、密码校验、解锁、逐页 OCR（带 32MB 位图上限）、句柄关闭与缓存清理。完全不依赖 Activity 与 Flutter 通道。 |


## android/app/src/main/res/

| 文件 | 作用 |
|---|---|
| `values/colors.xml` | 定义启动背景色 `#FAF7F2`（对应 `AppTheme.background`）与自适应图标底色 `#B3543A`（对应 `AppTheme.accent`）。 |
| `values/styles.xml` | 亮色 LaunchTheme 与 NormalTheme，启动窗口显示暖色背景直到 Flutter 首帧。 |
| `values-night/styles.xml` | 深色系统下的启动主题。刻意保持与亮色相同的暖色背景，避免黑到米色的启动闪屏（应用自身主题不跟随系统深色模式）。 |
| `drawable/launch_background.xml` | 纯色启动背景 drawable，取 `@color/launch_background`。 |
| `mipmap-*/ic_launcher.png` | 五档密度的传统图标，不透明方形。 |
| `mipmap-anydpi-v26/ic_launcher.xml` | 自适应图标声明，组合 `@color/launcher_background` 与 `@drawable/launcher_foreground`。 |
| `drawable/launcher_foreground.xml`、`drawable-nodpi/readvibe_mark.png` | 自适应图标前景，透明底书本位图，由 `tool/draw_launcher_icon.py` 生成。 |
| `xml/update_paths.xml` | FileProvider 授权范围。只公开缓存目录下的 `readvibe_updates/`，使系统安装程序能读取应用自己下载的安装包，其余私有文件不受影响。 |

## android/app/src/debug/ 与 android/app/src/profile/

| 文件 | 作用 |
|---|---|
| `AndroidManifest.xml` | 两个开发变体清单，仅为 Flutter 工具链追加 `INTERNET` 权限（热重载与断点调试需要）。 |

---

## assets/

| 文件 | 作用 |
|---|---|
| `fonts/SourceHanSerifSC-Regular.ttf` | 内置完整思源宋体常规字库，作为阅读页“宋体”选项与离线渲染兜底。 |
| `fonts/ARPLKaitiMGB-Regular.ttf` | 内置文鼎 PL 简中楷（AR PL KaitiM GB）字库，作为“楷体”选项。字库仅仅改动了 hhea 表的行间距，从 6 改成 0，让 SkParagraph 排出的行距与行框保持一致。其余数据都与原版相同，包括全部字形。字库覆盖 GB2312 的全部汉字、ASCII 与常用中文标点，并把缺失的字形交给系统字体补上。 |
| `licenses/arphic-public-license.txt` | 文鼎公众授权书原文。文本直接取自楷体字库的 name 表，由 `main.dart` 注册到开源许可页。 |
| `images/ai/deepseek.webp`、`chatgpt.webp`、`claude.webp`、`copilot.webp`、`gemini.webp`、`perplexity.webp` | 六个受支持 AI 翻译应用的图标，选区菜单用它标识翻译目标。 |

---

## docs/

| 文件 | 作用 |
|---|---|
| `USAGE.md` | 面向用户的操作说明。覆盖书架导入、搜索筛选、排序与信息修改、文件导出、三种阅读模式、文字选择与边缘拖选、章节编辑、PDF 阅读（缩放、跳页、书签、笔记、OCR）与更新检查入口。 |
| `ARCHITECTURE.md` | 本文件。按目录列出仓库内每个文件的用途。 |

---

## lib/（Dart 源码）

### lib/main.dart

| 文件 | 作用 |
|---|---|
| `main.dart` | 应用入口。初始化 Flutter 绑定、在 `runApp` 前调用 `PrivateSessionGate.instance.installBackObserver()` 抢先拦截锁定态系统返回键、切换到 `SystemUiMode.edgeToEdge`，随后启动 `ReadVibeApp`；以 `appNavigatorKey` 挂载全局导航键并在 `MaterialApp.builder` 顶部叠放 `PrivateLockOverlay` 与滚屏高刷监听器。 |

### lib/models/（纯数据模型，零框架依赖或仅 Material 枚举展示）

| 文件 | 作用 |
|---|---|
| `book.dart` | 全部书籍相关模型。定义 `BookFormat`、`BookAvailability`（含丢失原因中文标签）、EPUB 富文本四件套 `EpubContentStyle`/`EpubTextRun`/`EpubContentBlock`/`EpubLinkTarget`、出版社样式安全对比度判断；`EpubTextRun.link` 记录站内跳转目标，`EpubContentBlock.anchorIds` 保存该块覆盖的元素 id 供片段定位；`Chapter` 刻意保持同一性相等（正文惰性加载，值相等要么加载全部载荷要么误判），需要稳定键的调用方使用 `index`；`Chapter` 支持延迟加载代理与 EPUB 块计数存储；`Book` 持有元数据、字数摘要、封面路径、内嵌字体映射、自定义书架分组 `groups`（配合 `normalizeBookGroups` 按每本最多 12 个、每组最多 24 字符规范化且不切开代理对）与隐私书架标记 `isPrivate`，提供 JSON 编解码与 `copyWith`。另暴露三组章节标题判定函数（卷标题、导语类、独立尾章类）与正则，供 TXT 解析与目录分组复用；`currentTxtParserVersion` 驱动旧书重新解析。 |
| `reader_bookmark.dart` | 文字书书签模型。`ReaderBookmark` 以（章节、段落、字符）三元组锚定位置并携带摘录、章内百分比与时间。`fromJson` 对损坏记录返回 null，`clampBookmarkText` 截断时不切开代理对，`sortedReaderBookmarks` 按正文顺序排列，上限 500 条/本。 |
| `reader_note.dart` | 全新可视化高亮与富文本笔记模型。定义五种色标（`NoteColor`）、四种划线样式（`NoteStyle`：荧光/直线/波浪/虚线）与五种分类（`NoteCategory`），规范化自定义标签、字符截断、正文顺序/时间排序及 Markdown 导出格式。 |
| `book_content_revision.dart` | 正文修订号与冲突类型。`readContentRevision` 归一化持久化的修订号（旧书从零开始），`BookEditConflict` 表示保存时正文已被其他改动推进。 |
| `reader_settings.dart` | 阅读设置与进度模型。`ReaderSettings`（schema v9）涵盖字号、行高、七套主题（含 `sage` 豆沙绿与 `midnight` 墨蓝）及日夜主题记忆（`lastLightTheme`/`lastDarkTheme`）、粗细、字体、页边距、段距、段首缩进（`paragraphIndent`）、对齐方式（`textAlignment`）、屏幕方向锁定（`orientationMode`）、专注阅读行尺开关与高度（`focusRulerEnabled`/`focusRulerHeight`）、阅读模式、四档舒适预设（`ReadingComfortPreset`）、音量键翻页、单手翻页手感（`OneHandedTapMode`）、底部微状态栏、左边缘调亮、深夜压暗、暖光护眼、定时歇眼提醒、自动滚屏速率、书架续读头卡、自动检查更新与冷启动续读开关；`ReadingProgress` 保存章节进度、偏移与逐章快照；`PdfReadingProgress` 与 `PdfDisplayTheme` 独立于章节体系。 |
| `reading_paragraph.dart` | 阅读与搜索共用的段落投影。`readingParagraphs()` 统一纯文本与 EPUB 富文本两种章节为相同顺序的可见段落流；`ReadingParagraph` 携带正文与首行缩进前缀，`visibleParagraphBody()` 清理段首空隙；`contentOffsetForReadingParagraph()` 按顺序回查段落正文，把阅读坐标折回 `Chapter.content` 的字符偏移，供编辑器定位阅读行。禁止依赖 IO 与 Flutter。 |
| `search_match.dart` | 搜索结果展示契约。`SearchMatch` 接口约定标题、片段、命中文本与高亮区间，`BookSearchResult`（章节坐标）与 `PdfTextSearchResult`（页码坐标，可标 OCR）各自实现；`maxDocumentSearchResults = 500` 为统一上限，供搜索面板直接渲染。 |

| `library_filter.dart` | 书架筛选枚举 `ShelfFilter`（全部/最近/未读/格式）、视图模式枚举 `ShelfViewMode`（封面网格/舒展列表）及五向排序枚举 `ShelfSortOrder`（最近阅读/自定义顺序/最近导入/书名/阅读进度）与中文标签扩展。 |
| `reader_launch_args.dart` | 书架开书时的路由参数。携带 `Book`、封面截图 `ui.Image` 与书卡在屏幕上的 `Rect`，供开页过渡做共享元素动画。 |
| `release_notes_markdown.dart` | 纯 Dart 更新说明 Markdown 解析器与文本模型。将 GitHub Releases 说明解析为标题、段落、多级/任务列表、引用与 GitHub Alert、围栏代码块、表格、分隔线及 SHA-256 校验和等块级与行内片段结构，屏蔽未解析标记裸露并保护下划线标识符与 `<占位符>`。 |

### lib/repositories/（接口契约层）

| 文件 | 作用 |
|---|---|
| `reader_repositories.dart` | 全部持久化接口定义（8 个抽象接口）。`LibraryRepository`（书架：列表、可用性、信息修改、排序、自定义分组读写/重命名/删除与批量设组、隐私书架归属、单本与批量删除、孤儿数据回收、书架进度与设置）、`ReaderRepository`（文字阅读：进度、目录折叠组、章节替换、字数保存、删除）、`PdfReaderRepository`（PDF 进度、书签、笔记、显示主题）、`ReaderRepository` 另含文字书书签读写、`LibraryMaintenanceRepository` 另含 `measureStorageUsage`/`clearTemporaryCaches` 与返回类型 `StorageUsageReport`、`BookImportStore`、`AppDataDirectoryProvider`、`ImportedFontStore`、`ImportedPdfStore` 与返回类型 `StorageCleanupResult`。实体类 `StorageService` 同时实现前三个大接口，各消费者按需依赖窄接口。 |

### lib/controllers/（状态编排）

| 文件 | 作用 |
|---|---|
| `chapter_editing_controller.dart` | 章节编辑事务。`save()` 归一化换行、重建 `Chapter`、使字数缓存失效、经仓库替换章节、增量重算编辑章字数并回写摘要；返回 `ChapterEditResult` 携带新书籍与字数。阅读页只保留视图缓存与锚点恢复职责。 |
| `library_maintenance_controller.dart` | 空闲书架维护编排。逐本检查、逐本发布结果，以书籍快照同一性拒绝过期结果；页面忙碌或进入后台后在书籍边界暂停，保留本轮完成项并延后续扫。深度章节校验由存储层工作线程执行。 |
| `library_selection_controller.dart` | 书架多选状态控制器。管理多选开关、已选书籍集合、当前过滤书集内的全选/清空、按目标分组与批量操作集合收敛。 |
| `library_update_controller.dart` | 书架更新检查与安装编排。管理 24 小时自动静默检查计时器、上次成功检查时间读写、前台恢复补检、手动检查节流与新版本对话框调度。 |
| `private_shelf_controller.dart` | 隐私书架会话与锁控控制器。协调进入隐私书架的生物验证与密码解锁、PIN 设置/修改/关闭与清空书架流程，退后台后保持隐私书架与隐私阅读页面栈不重置，经单调时钟判断是否超出自动锁定时长再交由 `PrivateSessionGate` 锁定，并同步调用 `ReaderWindowController.setSecure` 开关窗口安全标志。 |
| `private_session_gate.dart` | 根级隐私锁屏门控。`PrivateSessionGate` 管理跨路由锁定状态、前置 `runApp` 返回拦截监听与验证流程；`PrivateLockOverlay` 挂载于 `MaterialApp.builder` 顶层，以整屏纸色界面屏蔽底层隐私阅读或隐私书架内容直到解锁或主动退回普通书架。 |
| `document_search_controller.dart` | 文档搜索会话控制器。串行化耗时搜索并只发布当前查询的结果，提交期间的新提交替换待处理项；对外暴露结果、进行中、已搜索与失败四种状态。 |
| `reader_auto_scroll_controller.dart` | 免手自动滚屏与定时翻页控制器。基于 `Ticker` 实现 `0.5×–3.0×` 连续滚动（`chapter`/`continuous`）与定时翻页（`simulation`），支持触屏即停与 900 ms 宽限自动续滚。 |
| `reader_jump_history_controller.dart` | 非线性跳转回溯栈控制器。维护有界 12 步返回栈与 1 步前进重做槽位，支持 9 秒可取消自动隐藏计时器。 |
| `reader_pagination_controller.dart` | 纯分页数学。把原始滚动范围取整到整视口页高，容差 0.01，供仿真模式滚动位置共用。 |
| `reader_progress_controller.dart` | 进度写序列化。把异步保存串成队列，保证旧的保存不会越过新的阅读位置落盘，错误经回调上报。 |
| `reader_search_controller.dart` | 书内搜索会话管理。保证同一时刻只有一个后台搜索会话，切换关键词即释放旧会话。 |
| `reader_selection_controller.dart` | 文字选区共享状态。以三个 `ValueNotifier`（激活、拖动中、被模态阻断）在阅读页、滚动位置与 SelectionArea 之间广播选区状态。 |
| `reader_word_count_controller.dart` | 阅读页字数状态。初始化时采用书籍已存字数，需要时后台重算逐章字数并持久化；以代数拒绝过期结果，暴露 `wordCount` 与 `chapterWordCounts` 两个监听器供目录与页脚消费。 |
| `reader_window_controller.dart` | 文字与 PDF 阅读及隐私书架共用的窗口协调器。串行提交状态栏显示请求、读取物理摄像头和系统栏 Insets、同步屏幕常亮 `setKeepScreenOn`，并通过按持有者引用的 `setSecure(owner, enabled)` 与 `setOrientationLock(owner, mode)` 分别协调 `FLAG_SECURE` 及睡前屏幕方向锁定与退出自动恢复。原生对应 `ReaderWindowHandler.kt`。 |

### lib/services/

| 文件 | 作用 |
|---|---|
| `storage_service.dart` | 持久化实现门面与书架状态核心。组合 `ChapterDiskStore`（章节分块落盘、按需解码与过期载荷清理）与 `StorageUsageService`（存储占用统计与临时缓存清理）；书架元数据存于应用数据目录的 `library.json`（tmp/bak/rename 原子提交，静态按根目录缓存解码结果，首次读取时从旧的 `readvibe_books` 偏好键一次性迁移并删除该键），避免高频进度写入连带重写整个书架；实现普通书架与隐私书架互不互通的自定义分组读/写/重命名/删除、单本与批量删除（`deleteBooks`）、恢复书籍元数据校验写入（`getAllBookMetadataRecords`/`upsertRestoredBookRecord`/`clearDeletedBookMarker`）与删除关联资源回收。写路径用全局队列串行化书架级操作与逐书章节写入，实现书架、阅读、PDF 三个仓库接口。`setBooksPrivate` 只改写书架元数据里的隐私标记，不会触碰章节载荷。 |
| `private_shelf_lock.dart` | 隐私书架的密码与验证设置。6 位数字密码只以加盐的 PBKDF2-HMAC-SHA256 摘要保存在偏好里，并在 `Isolate.run` 中完成派生计算。连续输错 5 次以后，密码键盘锁定 30 秒并在后续错输时倍增（最长 15 分钟），同时写入墙钟截止时间与经 `biometric` 通道 `clock` 读取的单调运行时间及开机计数，防止调改系统时间提前解除锁定。`PrivateShelfConfig` 记录已开启的指纹、人脸与默认验证方式，生物验证经 `biometric` 通道交给原生层。 |
| `library_backup_service.dart` | 本地 `.zip` 备份（schema v2，含富文本笔记迁移与合并）与非破坏性合并恢复服务。结合 `archive_safety.dart` 执行路径穿越与解压预算保护，绝不导出或覆盖隐私锁密码配置。 |
| `data_safety_vault_service.dart` | 防卸载双模式本地守护目录服务。经 `StorageVaultChannel` 以 SAF（`bindFolder`）或高级直选目录（`bindDirectFolder`）绑定外部目录（`ReadVibe_Vault/`），带去抖后台自动增量同步、指纹比对按需上传 `.rvbook`/字体、空间配额与 256 MB 设备可用余量拦截、孤立与隐私关闭即时清理、校验修复及一键解绑/清空/合并恢复。 |
| `storage_vault_channel.dart` | 原生 `com.readvibe.app/storage_vault` 通道的强类型 Dart 封装（SAF 与直连目录授权/绑定、所有文件权限检查与跳转、本地目录浏览与新建、`ReadVibe_Vault` 已有备份探测、磁盘空间、文件枚举、分块流式读写、删除与彻底清空；含 `VaultAllFilesStatus`、`LocalDirectoryItem`、`LocalDirectoryListing` 等模型）。 |
| `archive_safety.dart` | 归档解包安全助手。提供 `BoundedArchiveFileOutput` 与 `readBoundedArchiveBytes` 在流式解压期间实时拦截 ZIP 炸弹与超额载荷，并统一校验路径穿越、符号链接与解压条目/大小总预算，供 `.zip` 备份与守护 `.rvbook` 共同使用。 |
| `reading_session_store.dart` | 阅读会话状态持久化。记录最近活跃表面（`library` / `reader` / `privateShelf` / `privateReader`）及书籍 ID，供冷启动直达原阅读界面或拉起隐私锁门控恢复。 |
| `motion_service.dart` | 动效的显示与电源提示。任何运动的部件在运动期间持有一个理由，至少有一个理由时请求最高刷新率，最后一个理由释放 0.6 秒后撤回请求；理由 1.5 秒内未续期即自动过期，到期时间按单调时钟计算，系统改时间也不会让请求滞留。`handleScroll` 处理全应用的滚动通知，`powerSaveMode` 对外提供系统省电模式状态。原生对应 `MotionHandler.kt`。 |
| `frame_activity_log.dart` | profile 构建的帧数日志。每 10 秒输出一次这段时间绘制的帧数与最慢的构建、光栅耗时，画面静止时没有输出；release 与 debug 构建不启动。 |
| `reader_preferences_store.dart` | SharedPreferences 中的阅读态存取。管理文字进度、文字书书签与笔记、PDF 进度（含旧记录一次性迁移）、PDF 书签、笔记、显示主题、目录折叠组、普通书架与隐私书架各自独立的自定义分组列表，以及阅读设置；静态写版本队列保证旧写不会覆盖新写，已删书的读取一律短路返回空。 |
| `managed_book_resources.dart` | 导入二进制资源的生命周期。提供字体保存（.ttf/.otf、64MB 上限、文件名消毒）、PDF 副本保存（1GB 上限、原子 tmp 重命名）与删除；删除 PDF 源前先经网关清渲染缓存，路径白名单限定在应用私有目录内，防止误删兄弟资源。 |
| `book_id.dart` | 导入书籍的身份。`nextBookId` 在时钟重复或回拨时仍产出唯一 id（进程内单调序号加随机后缀），因为 id 同时用作章节目录、PDF 副本、内嵌字体族和阅读状态的键；`uniqueLibraryTitle` 为重复导入的同名书编号，不超过重命名上限且不切开代理对。 |
| `chinese_text.dart` | 中文检索折叠。`foldFullWidth` 把 U+FF01–FF5E 的全角 ASCII 映射回半角，折叠后符文数不变以保证高亮回映；`。`、`、`等中文标点保留原样。书架搜索与书内搜索共用。 |
| `resource_presence.dart` | 导入资源存在性缓存。封面、EPUB 背景图等文件只在导入时写入、随书删除，其存在性是路径的属性；`importedResourceExists` 每个路径只做一次 stat，避免 `build` 内逐帧同步 IO。 |
| `book_import_coordinator.dart` | 格式中立导入事务。按扩展名分发到各解析器，统一走 `BookImportStore` 落盘；识别、解析、保存三步经 `BookImportProgress` 上报，保存阶段带已落盘章节数，书架据此显示进度并判断导入是否还在推进；失败时回滚已导入的私有资源并保留原始解析错误；PDF 密码由书架层弹窗索取后重试。 |
| `android_book_picker.dart` | Android 选书与文件选择通道的 Dart 封装。`pickBooks` 调用原生多选 `book_picker` 取回一批缓存副本路径及单本错误列表，`pickFont` 与 `pickBackup` 分别用于单选字体和 `.zip` 备份包，取消返回 null，平台错误转成中文 `FormatException`。 |
| `book_export_service.dart` | 书籍导出。PDF 直接复制当前副本；文字书在 isolate 中按章节顺序写出 UTF-8 TXT（卷标题、富文本标题块、图片替代文本俱到，分块写入避免代理对截断），先落私有暂存再经 `BookExportDestination`（Android SAF 通道）由用户选择保存位置，完成后清理暂存。文件名净化并截 60 字符。 |
| `book_search_service.dart` | 书内全文搜索。一次会话把书籍与其规范化段落一次性送入 isolate worker，后续关键词只传查询串；规范化折叠大小写与空白，命中区间映射回原始 UTF-16 偏移保证高亮精确；LPM 缓存约 12MB 章节段落，单次扫描上限 500 条。`removeObsoleteData` 清理旧版搜索遗留目录。 |
| `epub_parser.dart` | EPUB 解析器库入口，通过 `part` 组织 `lib/services/epub/` 下的五个专职子模块（解包与工具、CSS 样式解析、文档/NCX/OPF 解析、媒体落地及目录/锚点链接解析）。在 isolate 中运行，处理清单资源与站点锚点引用；资源限额（输入 256MB、条目 2 万、展开 512MB、单图 64MB）可注入，失败时清理已落地资源目录。 |
| `epub/epub_archive_utils.dart` | EPUB 归档流式读取、GBK/Big5 条目名兼容、IDPF/Adobe 字体混淆识别、XHTML 自闭合标签规整及大小/条目安全校验助手。 |
| `epub/epub_css_resolver.dart` | 出版商安全 CSS 子集解析（带注释/字符串/括号平衡分词、`@media` 筛选、伪类/属性精准匹配及有序样式覆盖），映射为 `EpubContentStyle`。 |
| `epub/epub_document_parser.dart` | XHTML 内容文档遍历（块级后代拆分与行内连续 Span 缓冲）、富文本块构建与图片/SVG/脚注元素采集。 |
| `epub/epub_media_store.dart` | EPUB 内嵌封面、插图（SHA-256 落盘）与 `@font-face`（含 IDPF/Adobe 解混淆还原）落地存储与清理。 |
| `epub/epub_navigation.dart` | OPF spine/manifest 读取、NCX/Nav 目录生成（含无锚点首段拆分）以及跨章节锚点与站内 `<a href>` 链接解析。 |
| `mobi_parser.dart` | Kindle 解析入口，基于纯 Dart `KindleBinaryReader` 解析无 DRM 的 PalmDOC、MOBI 7、AZW 与 AZW3/KF8，提取 EXTH 元数据、剔除样式与脚本标签后复用 `buildBookFromText` 章节规则，DRM 与固定版式显式报错且不写脏书架。 |
| `mobi/kindle_binary_reader.dart` | 纯 Dart Kindle 容器与压缩引擎。支持 `<264B` 短头、PalmDOC LZ77、HUFF/CDIC 递归解压、多记录 `INDX`/`TAGX`、KF8 `FDST`/`SKEL`/`FRAG` 拼接与 `TEXtREAd`。 |
| `pdf_import_service.dart` | PDF 导入。校验文件后存入私有 pdf 目录，经渲染网关获取页数；仅权限加密（空用户密码）自动本地解锁，真密码保护时抛出 `PdfPasswordRequiredException` 由上层索取密码；失败清理副本。 |
| `reader_ergonomics_service.dart` | `com.readvibe.app/reader_ergonomics` 通道的可注入 Dart 封装。管理窗口亮度覆写、本机电量查询与音量键翻页流。 |
| `reading_stats_service.dart` | 纯本地离线阅读习惯统计与前台会话计时器（`ReadingStatsService`、`ReadingSessionTracker`）。维护 90 天按日阅读秒数、近 7 天每日分钟序列（`last7DaysMinutes`）、单书与累计时长、连续天数计算、闲置/切后台暂停落盘及定时歇眼提醒。 |
| `reading_pace_estimator.dart` | 纯本地零外部依赖阅读时长估算与日夜主题记忆助手（`ReadingPaceEstimator`、`DayNightThemeHelper`），按 CJK 450 字/分与拉丁 220 词/分估算本章及全书剩余时长。 |
| `shelf_view_prefs.dart` | 书架视图模式与五向排序持久化存储（`ShelfViewPrefs`）以及无副作用稳定排序函数 `sortShelfBooks`、统一进度换算 `computeShelfBookProgress`。 |
| `text_polish_service.dart` | 本地非破坏性阅读净化引擎（`TextPolishConfig`、`TextReplaceRule`、`TextPolishService`）。在渲染时内存执行广告/网址行过滤、多余空行规整、中文半角标点修正与普通/正则替换屏蔽，绝不改写原始文件。 |
| `pdf_comfort_prefs.dart` | 按书持久化 PDF 自动裁白边与连续纵向滚动偏好的轻量存储服务。 |
| `pdf_renderer_service.dart` | PDF 平台网关。定义 `PdfRendererGateway`、`PdfContentBoundsGateway` 抽象与数据类（搜索结果、大纲项、批注、正文边界），`PlatformPdfRendererGateway` 注入到阅读页；`PdfRendererService` 静态封装 `com.readvibe.app/pdf_renderer` 通道的全部渲染、区域切片、内容边界探测、搜索、大纲、批注、解锁、OCR、单页文字层提取与缓存清理调用。 |
| `txt_parser.dart` | TXT 解析与章节识别。探测 UTF-8/UTF-16/Windows-1252/GBK/Big5 编码（含 ASCII 占比护栏、拉丁可读性评分与繁体章节规则）；2KB 分片安全解码 Big5；以句读等散文特征排除伪标题；`buildBookFromText` 供 DOC/DOCX、Kindle 复用；`upgradeLegacyTxtBook` 用旧版本号驱动重解析。 |
| `word_parser.dart` | Word 文档导入。DOCX 经 `_rels/.rels` 主文档发现、`InputFileStream` 按需读包、`styles.xml`（含 `outlineLvl`）与 `endnotes.xml` 解析，跳过修订/隐藏域并去重 `mc:AlternateContent`，提取多嵌套与内容控件表格；旧版 `.doc`（含 RTF/MHTML/Word6 兼容）委托 Apache POI 在 Android 后台提取纯文本，`PK` 误命名 `.doc` 自动切回 DOCX。 |
| `word_count_service.dart` | 字数统计服务。按 Unicode scalar 计数（代理对不重复计，排除空白），isolate 后台执行；结果按 `书ID:大小:解析版本:章节数` 缓存并去重在途请求，编辑章后以代数失效；含千分位格式的全文与逐章展示函数。 |
| `font_service.dart` | 字体导入与加载。直接复用原生 `AndroidBookPicker.pickFont()` 选入 `.ttf`/`.otf`（已移除 `file_picker`），经 `ImportedFontStore` 保存并以时间戳命名家族注册到 Flutter 引擎，加载失败自动回退系统字体且不丢其他设置；静态去重防止重复注册与并发重复加载。 |
| `incoming_file_service.dart` | 外部 ACTION_VIEW 文件接收。原生复制到缓存后经通道通知，静态处理器串行消费避免两个文件管理器启动竞态；单个文件解析失败只跳过该文件，队列中其余文件继续导入，通道本身不可用才停止本轮；结构化错误经回调上报。 |
| `system_text_action_service.dart` | 系统文字动作服务。经 PackageManager 查询可接收翻译/搜索的应用，产品白名单圈定六个 AI 应用与 Edge/Chrome/系统浏览器；支持记住默认目标、清除默认与显式启动校验。 |
| `update_service.dart` | 更新检查。通过原生 `app_update` 通道 `appVersion` 查询本机版本（已移除 `package_info_plus`），同时请求国内镜像线路（`feedMirrorHosts`）与 GitHub Releases 接口，第一条取到正式版 JSON 后再给其余线路 800 毫秒，在全部答复里取最新版本，避免镜像缓存的旧版本盖过新版本；三轮段比较版本号，解析 arm64 APK 资产并校验下载地址确实指向本仓库的发布路径，安装包摘要优先取资产自带的 `digest`，缺失时回退发布说明里的 `SHA-256：` 行（兼容反引号与加粗包裹）；给出“有新版/已最新/检查失败”三态结果，同一时刻只保留一次在途检查。 |
| `update_download_service.dart` | 安装包下载与安装。线路依次为国内镜像（`mirrorHosts`）与 GitHub 直连，默认优先沿用 `SharedPreferences` 中记住的上一次成功下载线路（首次下载或旧线路失效时选用主国内镜像），不提前测速直接开始取包。仅当当前线路不可用，或连续 `slowWindow`（6 秒）低于 `lowSpeedThreshold`（512 KB/s）时，才在当前续传偏移处并发向其余备用线路各取至多 1 MB 样本测速（3 秒超时，首条完成后再等 800 毫秒，GitHub 直连速度先除以 1.5 再比对），并切换到最快路线，测速样本与已落盘字节直接通过 `Range` 续传接续；已测速阶段持续落后于下一条备选一半速度达六秒也会继续切换，接近完成时不再换线。字节先写入会话目录内的 `.part` 文件，长度、ZIP 魔数与 SHA-256 全部通过后改名为正式 APK 并记住本次完成下载的线路；跨线路续传只在存在摘要时启用，失败即删除本次会话目录，两天前的旧会话在开始时清理；支持取消与进度回调，安装经 `app_update` 通道转交原生层。 |
| `storage/chapter_disk_store.dart` | 章节分块存储引擎。实现 `LazyChapterStore`/`LazyChapter` 按需解码、12 章 LRU 缓存、`Isolate.run` 去重后台预取（`prefetch`）、分批在 worker isolate 同步编码/校验/落盘、30 秒 IO 超时及损坏/写半截载荷识别。 |
| `storage/storage_usage_service.dart` | 存储占用测算、临时缓存目录枚举清理（PDF 渲染与 OCR 缓存、下载更新、选中字体临时文件、`readvibe_backup_import` 临时目录等）与孤儿资源回收。 |
| `storage/obsolete_search_cleanup.dart` | 独立小模块。删除旧版全文搜索在应用数据目录遗留的 `search/` 目录，含路径越界防护。 |
| `storage/chapter_payload_codec.dart` | 章节载荷编解码。`encodeChapterPayload` 写入章节 JSON（富文本块含全部可见文本时不重复写纯文本），`decodeChapterPayload` 还原章节数据并为损坏的富文本重建兜底纯文本；禁止依赖 IO 与 Flutter。 |
| `storage/chapter_revision_cleanup.dart` | 过期章节载荷回收。在持有章节写队列时执行，正常清单与备份清单引用的载荷一律保留，清单损坏即放弃本次回收。 |

### lib/theme/

| 文件 | 作用 |
|---|---|
| `app_theme.dart` | 全局设计系统。定义暖米色调色板常量、阅读主题色 `ReaderThemeColors`（浅色、暖色、豆沙绿、深色、墨蓝与 OLED 纯黑六套具体主题，跟随系统时在暖色与深色之间选择）、`getReaderTheme`、`systemUiOverlayStyle`，以及接入 `AppButtonStyles`、禁用 Material 水波纹的完整亮/暗两套 `ThemeData`。 |
| `reader_comfort_palettes.dart` | 护眼纸面拓展调色板（`kSageReaderColors` 豆沙绿、`kMidnightReaderColors` 墨蓝）与 WCAG 2.1 AA/AAA 对比度审计工具函数。 |
| `app_button_styles.dart` | 全应用按钮样式与弹性动效中心。统一输出 `FilledButton`、`ElevatedButton`、`OutlinedButton`、`TextButton`、`IconButton`、`SegmentedButton`、`Chip`、`Switch` 与 `Checkbox` 主题及覆盖样式，通过 `backgroundBuilder` 渲染 `_TactileButtonChrome` 实现全按钮（胶囊背景、描边、微光渐变与前景文字图标）整体弹性下压（含 55ms 保底按压脉冲与弹簧回弹），全局彻底消除黑色水波纹闪烁。 |
| `app_motion.dart` | 动效令牌、物理弹簧预设与开书过渡。除既有时间/曲线令牌与 `buildFadeScaleRoute` 三阶段开页路由外，新增统一弹簧处方 `AppSpring`（`snappy` / `bouncy` / `fluid` / `gentle`）与基于真实 `SpringSimulation` 求值的 `AppSpringCurve`，让隐式动画与路由转场均可复用原生弹簧物理阻尼。 |
| `app_overlay_theme.dart` | 阅读主题下的界面覆盖层。`AppOverlayTheme` 依据 `ReaderThemeColors` 现场派生整套主题（通过 `AppButtonStyles` 统管全套按钮、分段控件、Chip、Switch、Checkbox，及输入框、对话框、抽屉、菜单、Tooltip、滑条、ListTile），全局置为 `NoSplash` 与全透明覆盖层，保证任何页面上浮出的控件与当前阅读纸色一致且点击不黑闪。 |
| `app_spacing.dart` | 间距与圆角令牌。`AppSpacing`（4/8/12/16/24/32）与 `AppRadius`（8/12/16/24 胶囊/28 悬浮弹窗）。 |

### lib/widgets/

| 文件 | 作用 |
|---|---|
| `app_toast.dart` | 全局悬浮灵动胶囊轻提示（`AppToast`）。基于根 `OverlayEntry` + `RepaintBoundary` 纯合成层驱动（零毛玻璃与零底层重绘），按正文长度自适应紧凑胶囊/圆角卡宽度，底色、微光渐变、描边、文字、柔和阴影与语义徽标完整跟随当前书籍/页面主题（浅色、暖色、深色、纯黑）；支持 `SpringSimulation` 弹簧上浮、连续触发时的原地宽幅形变（`AnimatedSize` + 微弹不闪烁）、错误态水平阻尼微震、可选行内操作胶囊（如删除书签/笔记后的「撤销」与底部细线倒计时条）、语义色徽标/高亮色珠/加载指示与下滑轻触关闭，并始终浮于面板和对话框之上且不拦截外部操作。 |
| `app_dialog.dart` | 应用统一对话框。`showAppDialog` 捕获主题上下文并控制入场/退场时长与遮罩透明度，`_AppDialogRoute` 以 `AppSpringCurve.bouncy` 弹性曲线从 91% 尺寸微浮居中到达并快速利落退场；`AppDialog` 规范内边距与最大宽度；`AppDestructiveButton` 以错误色呈现破坏性操作（填充或描边两态）。 |
| `app_sheet.dart` | 应用统一全沉浸底部面板。`showAppSheet` 通过轻量 `ModalBottomSheetRoute` 承载可滚动面板（无毛玻璃模糊，保留背景正文可见与低开销）并补齐 `sheetCurve` 入场与翻转退场；`AppSheetSurface` 使用 `_SheetTopRimPainter` 绘制 28dp 顶圆角细高光边线并在底色内包裹透明 `Material` 保护子级 `ListTile` 交互态，保持纸面直达屏幕底部全沉浸与平滑 `AnimatedSize` 高度形变；新增零 `saveLayer` 渐变组件 `AppScrollEdgeFade` 消除滚动区顶底硬切；`AppActionSheet` 采用固定顶栏+可滚动列表与按压弹性反馈。 |
| `app_popup_menu.dart` | 主题化弹簧锚点弹出菜单。`AppPopupMenuButton` 通过自定义 `_AppPopoverMenuRoute` 替换原生线性裁剪 `showMenu`，沿锚点角落执行 `0.90 → 1.0` 弹簧缩放与微幅位移动画、菜单项交错呈现、行按压弹性反馈及触觉刻度；可选的 `menuRightInset` 把菜单右缘钉在距屏幕右边固定距离处以对齐内容列。 |
| `app_micro_interactions.dart` | 通用高频微交互原语集合。包含方向感知弹簧滚动数字/读数 `AnimatedRollingText` / `AnimatedRollingNumber`、自绘笔触勾线弹簧徽标 `AnimatedCheckBadge`、`复制 → ✓ 已复制` 原地形变按钮 `AppCopyMorphButton` / `AppCopyMorphIconButton`、弹簧状态图标 `AnimatedPopIcon`、单次交错入场 `StaggeredEntrance` 及高度+渐显+位移组合显现容器 `AppReveal`。 |
| `app_scrub_slider.dart` | 指尖跟手弹性进度滑轨（`AppScrubSlider`）。静止时为纤细 4dp 轨道与圆钮，触碰首帧即以弹簧物理展开轨厚与圆钮，并在指尖正上方经 `CompositedTransformFollower` 弹出视口边界钳制的悬浮实时读数胶囊（滚动数字 + 章节名/进度百分比）与离散刻度轻触感；用于文字阅读页底部章节快拖与 PDF 底部页码快拖。 |
| `app_segmented_control.dart` | 弹簧物理滑块分段控件与切页过渡（`AppSegmentOption`、`AppSegmentedControl`、`AppTabTransition`）。基于 `SpringSimulation` 实现可打断弹簧滑动、按运动速度液态拉伸、图标文字随滑块位置实时渐变着色及轻触感反馈（提供悬浮浅色/深色卡与强调色滑块两套变体）；`AppTabTransition` 提供方向感知横向微滑、淡入淡出与平滑高度形变。 |
| `app_choice_pill.dart` | 弹性动画胶囊选项组件（`AppChoicePill`）。全面替代原生 `ChoiceChip` / `FilterChip` / `ActionChip`，提供平滑底色/描边/微光阴影过渡、选中弹簧跃动与无跳动宽度切换。 |
| `app_switch.dart` | 真实弹簧物理液态开关组件（`AppSwitch`、`AppSwitchTile`）。由 `SpringSimulation` 驱动，支持轻触切换与左右跟手拖拽切换，圆钮随运动速度与按压动态液态拉伸并伴随轨道颜色实时插值与触觉刻度。 |
| `pressable_scale.dart` | 保底弹簧按压反馈。用 `Listener` 监听原始指针事件并由 `AnimationController` + `SpringSimulation` 驱动，确保即便是极短轻触也能完整压下并弹性回弹，且不劫持内部点击手势。 |
| `side_drawer.dart` | 左侧滑出抽屉。`showSideDrawer` 推入自绘遮罩的弹出路由：拖动时面板与手指 1:1 同步，遮罩透明度由同一拖动量换算；松手时速度超过 200 像素/秒按方向决定，否则拖过四成宽度才关闭；关闭从松手位置接着滑出，未关闭则以临界阻尼弹簧带着松手速度回位，回位途中可以再次抓住。书架全局设置使用它。 |
| `book_card.dart` | 书架网格书卡。复用 `EditorialBookCover` 为无封面书呈现莫兰迪双色编辑部排版封面，支持封面图、章节/页数进度折算、可用性角标与多选勾选徽标（不改变 `paintedHeight` 高度计算）。 |
| `book_cover_art.dart` | 书架无封面书莫兰迪编辑部排版封面（`EditorialBookCover`、`EditorialCoverPalette`）。8 套亮/暗双模 WCAG AA+ 莫兰迪纸面色板，按书名确定性哈希着色，供书卡、舒展列表与续读头卡共用。 |
| `book_list_tile.dart` | 书架舒展列表行组件（`BookListTile`）。复用 `EditorialBookCover` 与 `GlobalObjectKey('book-cover-source-${book.id}')` 保证开书共享过渡，展示作者、格式标签、章节/页数、字数、相对阅读时间、横向进度条与多选态。 |
| `chapter_list.dart` | 全屏目录面板。支持顶部全书进度百分比与本章预计剩余时长副标题、正序/倒序一键切换（带当前章强调竖条指示与精准定位）、分卷折叠与按需构建；行尾显示逐章字数。 |
| `chapter_editor_sheet.dart` | 章节编辑器。顶栏由关闭键、章节标题输入框、查找替换开关与保存按钮组成；正文框不自动聚焦，打开时按 `initialAnchorOffset` 把阅读所在行钉到视口顶部（读取 `RenderEditable` 的光标矩形，天然对齐整行）；查找替换面板在当前章内定位匹配，`_FindHighlightController` 直接在文本跨度上着色，因此未聚焦也能看到命中，支持上一个、下一个、单次替换与全部替换（上限 500 处）；深度处理 Android 系统栏：键盘弹出时恢复编辑区、路由非当前或退后台时暂停，并以 1.1 秒延时重试恢复；富文本章节保存前弹确认（本章转纯文本）；脏内容关闭时询问放弃；保存失败原样展示错误。 |
| `reader_note_composer_sheet.dart` | 富文本笔记编撰面板。支持配置五色高亮、四种划线样式、五种笔记分类、自定义标签及 8,000 字想法输入。 |
| `reader_note_quick_sheet.dart` | 正文划线轻触快速面板。原地切换颜色或线型样式、删除、复制、生成金句卡或打开完整编撰面板。 |
| `reader_notes_hub_sheet.dart` | 阅读页综合“笔记与书签”面板。三分栏检索过滤（全部/批注/书签、颜色、分类、排序），支持左滑删除（附撤销提示）、直接新增笔记、导出 Markdown 与主题匹配金句卡。 |
| `reader_quote_card_sheet.dart` | 高清金句卡片工作室。提供宣纸书笺、豆沙青笺、素雅留白、典藏色卡、墨韵深夜与墨蓝星夜六种版式（自动按当前阅读主题预选）与三档字号及细节开关，导出高分辨率 `.png` 图片或复制纯文本。 |
| `reader_note_card.dart` | 笔记列表卡片通用组件。展示颜色边条、分类标签、摘录原文、用户想法、自定义 `#标签` 与快捷操作栏，在单书面板与跨书笔记本共用。 |
| `reader_selection_toolbar.dart` | 自绘选区悬浮工具栏。支持弹簧锚点弹出与选区拖拽平滑跟随、五色荧光按压回弹、四类划线样式弹簧滑动指示胶囊、写笔记、复制、一键“书内搜”、金句卡、翻译、网页搜、分享与全选。 |
| `pdf_page_grid_sheet.dart` | PDF 可视化缩略图页码总览面板（`PdfPageGridSheet`）。支持 3/4/5 列响应式缩略图网格、有界 2 并发按需渲染、全部/书签/笔记筛选胶囊、书签/笔记角标与当前页高亮聚焦。 |
| `pdf_page_text_sheet.dart` | PDF 单页文字面板。把文字层或 OCR 结果放入可选区面板，除复制、分享与系统文字动作外新增直达“写笔记”。 |
| `book_search_sheet.dart` | 书内搜索面板。泛型绑定 `SearchMatch`，支持 `initialQuery` 预填并自动发起检索（供长按选区一键“书内搜”使用），防重复提交与过期回包；按命中区间绘制加粗高亮片段。 |
| `reader_settings_sheet.dart` | 紧凑三栏阅读设置底栏（排版/翻页/护眼，上限 58% 屏高保留正文预览）。整合四档舒适预设、字号/行高步进与快选、行内字体区、段首缩进与对齐方式、排版净化入口、单手翻页手感、屏幕方向锁定、音量键翻页、左边缘调亮、自动滚屏入口、七色纸面主题横向色块、专注阅读行尺开关与高度调节、亮度滑轨、深夜压暗、暖光滤镜、底部微状态栏与歇眼提醒。 |
| `font_settings_section.dart` | 精简字体选择区。基于 `AppSegmentedControl` 的系统/宋体/楷体/导入四选一弹簧滑块，行内提供 `+ 导入` / `更换` 胶囊触发本地字体导入。 |
| `global_settings_sheet.dart` | 全局设置侧栏（书架左上角打开）。顶部展示纯本地“阅读时光”摘要卡片（含近 7 天阅读节律微柱图），“阅读体验”收纳书架续读头卡与冷启动恢复开关，整合隐私书架、读书笔记、数据安全与备份、字体区、折叠式 `StorageUsageSection`、外部应用重置、更新与开源许可。 |
| `shelf_continue_card.dart` | 书架顶部“继续阅读”编排头卡。复用 `EditorialBookCover` 展示最近阅读书籍微型封面、进度条、今日阅读时长徽标、一键“继续”胶囊与关闭隐藏按钮。 |
| `reader_focus_ruler.dart` | 纯视觉零模糊专注阅读行尺（`ReaderFocusRulerOverlay`）。上下柔和遮幕与 0.6dp 细线框定阅读行带，仅右侧 `26×44dp` 微拖块接收垂直拖拽，正文点击/滚动/选区零拦截。 |
| `reader_status_footer.dart` | 沉浸阅读底部微状态栏。以 10.5sp 等宽数字安静展示章节/页码进度、按分钟对齐时钟、矢量微电量图标以及底部 1.5dp 全书进度细线（零指针拦截）。 |
| `reader_auto_scroll_bar.dart` | 自动滚屏弹簧悬浮控制栏。支持单行展开与点击收起为迷你速率胶囊、加减速、速度读数（轻触重置 1.0×）、暂停/继续与关闭，零毛玻璃。 |
| `reader_brightness_overlay.dart` | 零 `saveLayer` / 零模糊的 `ReaderEyeShieldOverlay`（单通道预合成深夜压暗与暖光护眼滤镜）及左边缘调亮瞬态胶囊 `ReaderBrightnessHud`。 |
| `reader_jump_back_pill.dart` | 非线性跳转后浮现的弹簧返回/前进重做胶囊，带细线倒计时与水平轻滑关闭，自动避让底栏与状态条。 |
| `text_polish_sheet.dart` | 本地非破坏性「阅读净化与排版清洗」底栏。基于当前章节首段提供实时前后对比预览卡片，管理广告过滤、空行规整、中文标点修正与自定义普通/正则替换屏蔽规则。 |
| `library_backup_sheet.dart` | 便携压缩包 (`.zip`) 导出与非破坏性合并恢复交互面板。 |
| `data_safety_sheet.dart` | 数据安全与备份统一面板。以平滑分段页签整合“防卸载守护目录”（支持系统 SAF 直达 `Documents` 与“应用内自选目录（高级）”双绑定模式、状态看板、配额选择、增量同步、核验清理、解绑清空与一键恢复）与“便携压缩包 (.zip)”。 |
| `vault_directory_picker_sheet.dart` | 主题化应用内守护目录浏览器（高级模式）。按需引导开启“管理所有文件”权限，提供 `Documents` / `Download` / 内部存储快捷跳转、面包含已有 `ReadVibe_Vault` 备份徽标、安全新建子文件夹及一键选中绑定。 |
| `library_batch_bar.dart` | 书架多选悬浮胶囊底栏。多选模式下以弹性上浮圆角胶囊底座呈现滚动已选计数徽标与批量设组（“分组”）、“移入隐私”/“移出隐私”、批量“删除”操作。 |
| `library_group_bar.dart` | 书架分组筛选与管理控件。包含水平分组胶囊栏 `LibraryGroupBar`（支持尾部 `onClose` 收起按钮）、自定义分组管理面板 `showShelfGroupManagerSheet`（新建/重命名/删除）及单本与三态批量分配面板 `showAssignBookGroupsSheet`。 |
| `library_reorder_grid.dart` | 书架网格展示、拖动排序视图与固定视口物理边界 `PinnedShelfScrollPhysics`。 |
| `private_shelf_sheets.dart` | 隐私书架的交互面板。`_PinSheet` 自绘 6 位圆角密码格与数字键盘，支持逐位弹簧跃动、错码红闪阻尼微震与校验通过时的左到右绿色波浪级联确认及锁标形变；由于键盘是自绘的，系统输入法接触不到密码。`unlockPrivateShelf` 先调起默认的生物验证，失败或取消后再显示密码键盘。忘记密码的时候，已开启的生物验证可以用来重设密码；两种验证都没开启时由调用方清空隐私书架。`showPrivateShelfSettings` 负责开关指纹和人脸、选择默认方式、修改密码与关闭隐私书架。 |
| `library_search_controls.dart` | 书架搜索与统一视图/排序/筛选控件。`LibraryFilterButton` 弹出合并菜单（封面网格/舒展列表切换、五向智能排序、状态与格式筛选、`显示/隐藏分组栏`与直选自定义分组，菜单右缘与书架右边线对齐）；`LibrarySearchControls` 组合圆角搜索框（可清除）与激活筛选 `InputChip`。 |
| `release_notes_view.dart` | 更新说明结构化渲染组件。基于 `release_notes_markdown.dart` 的解析节点与 `AppOverlayTheme` 浅/暖/深/纯黑主题配色渲染标题竖条、行内代码微底色、悬挂缩进列表、引用/Alert、水平可滚代码块与表格及底部 SHA-256 校验框。 |
| `app_update_dialog.dart` | 新版本对话框。缓存解析后的更新说明节点并用随主题着色的 `RawScrollbar` 与可滚动视口通过 `ReleaseNotesView` 渲染，展示安装包体积，一个按钮串起下载、校验与调起安装三步；测速阶段显示不定进度条，下载中显示线路、百分比与实时速率且可随时取消；下载成功后失败重试不再重复下载，安装权限缺失时提示去系统设置开启后直接重试。 |

### lib/screens/

| 文件 | 作用 |
|---|---|
| `library_screen.dart` | 书架页视图协调核心。委托 `PrivateShelfController`、`LibraryUpdateController` 与 `LibrarySelectionController`、`DataSafetyVaultService` 与 `ReadingSessionStore` 管理冷启动阅读恢复、防卸载自动增量同步、隐私锁与窗口安全、更新检查及多选批量操作，并承担外部来书串行接收与响应式书架布局。 |
| `library_notes_screen.dart` | 跨书笔记总览页。按 `privateMode` 严格隔离普通“读书笔记”与“隐私笔记本”，提供统计看板、多维筛选、全文搜索、金句卡片生成与原书精准跳转。 |
| `reader_screen.dart` | 文字阅读页库入口与核心状态（通过 `part` 拆分为 `lib/screens/reader/` 下的四个专职子文件），打开隐私书籍（`book.isPrivate`）时经 `ReaderWindowController.setSecure` 同步启用 `FLAG_SECURE`。承担冷启动/跨书笔记锚点恢复、正文划线集合渲染与点按响应、自定义选区工具栏与全部既有排版/翻页控制。 |
| `pdf_reader_screen.dart` | PDF 阅读页。同步按 `book.isPrivate` 调用 `ReaderWindowController.setSecure` 与 `setKeepScreenOn` 并接入 `chromeInsets`/`contentInsets` 安全区；加载进度、书签、笔记、显示主题与应用主题后即刻渲染首屏与预热邻页；支持双指缩放与双击 2.5× 弹性缩放并去抖触发原生 `renderPageRegion` 高分局部重绘，提供原始色彩/暖纸/色相保留智能深色/纯黑 OLED 四档主题、两行宽松底栏、立即展开的本页文字与内联重 OCR、撤销提示条、缓存自愈以及退出时驱逐 `ImageCache`、取消搜索并关闭原生句柄。 |

### lib/screens/reader/

| 文件 | 作用 |
|---|---|
| `reader_mode_views.dart` | 文字阅读页三种阅读模式（分章、有界滑动窗口连续滚动、仿真）视图构建、`SliverVariedExtentList.builder` 布局与零漂移锚点对齐实现。 |
| `reader_overlay_bars.dart` | 文字阅读页顶部/底部浮动菜单栏、滚动章节读数、书签弹簧图标、多章底部快拖进度滑轨（带实时章节悬浮预览气泡）及按行界自动计算内边距的展开逻辑。 |
| `reader_page_turn.dart` | 仿真/平滑翻页手势拖拽处理、页角跟随、弹簧惯性收尾及邻页预热渲染。 |
| `reader_sheets_and_links.dart` | 文字阅读页目录/搜索/书签/编辑/设置五面板协调、EPUB 站内引用跳转与脚注弹窗。 |

| 文件 | 作用 |
|---|---|
| `reader_epub_layout.dart` | EPUB 排版引擎。测量（按基行数取整的块高）、锚点映射（标题优先的章内定位）、渲染（富文本块到 Widget：安全对比度前景色、混合出版商背景、图片高度钳制与替代文本兜底）；左对齐与两端对齐的文本块交给 `ReaderJustifiedText`；含链接的块改由 `_EpubLinkedText` 有状态渲染，它持有并释放 `TapGestureRecognizer`，测量路径不生成识别器；行高基准由仿真模式下注入的函数解析，与用户的字体设置联乘。 |
| `reader_justified_text.dart` | 正文两端对齐。先按原样排版找出换行位置，再给每个自动换行的行设置单独的字距，把余量分到汉字之间和单词之后的空格上，换行位置因此保持不变，分页与文字坐标不受影响。段首空白缩进不参与拉伸，行末全角后标点以负字距收成半宽，字体支持 `halt` 时行首前标点改用半宽字形。结果用第二次排版核对，连写字形吞掉间距的行按实测比例重新分配一次，仍不吻合的行保持原样，换行变化时整段放弃对齐。结果按文本、宽度与样式缓存。默认文本样式动画途中保持原排版；所在列表正在滚动的长文本与标记为远离视口的文本只取已有结果，列表静止或回到视口附近后再补算。 |
| `reader_pagination_support.dart` | 分页与翻页支持（15 类）。`SimulationLayoutSignature` 判定布局参数变化；`ExactScrollExtentSliverChildBuilderDelegate` 把未知章尾的滚动估值锁到精确页高，避免最后页“回跳”；`FullViewportPagingScrollController` 把滚动范围补齐整页（补尾空白纸）；`SelectionAwareScrollController` 在选区存在时保持滚动位置不丢失；`ReadingTextAnchor`/`ScrollSnapshot` 描述恢复锚点；`SmoothTurnPages` 与 `CurlBookTurnPages` 分别实现位移翻页，以及跟随手指卷起页角的仿真翻页。卷页几何 `PageCurlGeometry` 在折痕坐标系中构造平铺正面、纸背与下层页三块区域，并按带宽裁剪来避开竖直折痕的无穷远控制点。`PageCurlClipper` 负责裁出平铺正面与纸背，供页面和镜像背面使用。`PageCurlPainter` 在底层绘制下层阴影与纸色，再在顶层叠上卷曲高光。翻起页投在平铺页上的影子由沿其自由边铺开的顶点条带一次绘出：各圈顶点的透明度按高斯衰减计算，在卷折附近与尖角处按纸片厚度和角度减弱，因此不需要离屏模糊。 |
| `reader_layout_cache.dart` | 阅读会话缓存。以章节序号（而非 Chapter 对象）为键缓存段落与测量高度，容量受章节数与字符数双上限约束；正文变化整体失效，排版与宽度签名单独失效已测高度。仿真模式的测量结果是 `ChapterItemExtents`：标题、每个正文块（含段距）与收尾项各自的高度，以及全章总高。页面列表用它作 `itemExtentBuilder`，翻页时新建的目标页与纸背列表直接从所在页开始排版，不再从章首逐段排到当前页。 |
| `reader_selection_support.dart` | 文字选区组件。包裹正文并接入自定义 `ReaderSelectionToolbar`，提供复制、高亮划线、写笔记、金句卡、分享、全选与六个受控翻译/搜索目标。 |
| `reader_note_highlights.dart` | 正文内联高亮绘制与命中引擎。以 `RenderNoteHighlights`、`ReaderAnnotatedParagraph` 与 `ReaderNoteHighlightRegistry` 在不改动正文排版与分页高度的前提下绘制荧光/直线/波浪/虚线及批注圆点并支持点按定位。 |
| `reader_selection_edge_scroller.dart` | 边缘拖选自动滚动。手柄或拖选位置进入上下 56px 边缘带时，以 Ticker 驱动最高 420px/s 的速度滚动；由选区状态启动停止、按键与机型顶栏变化重算夹持，`_EdgeSelectionDelegate` 替换 SelectionArea 的默认边缘行为。 |
| `reader_selectable_block.dart` | 保活选区块。实现 `SelectionRegistrar` 透传注册并监听所有子文本Selectable，被选中内容（含屏外端点）由 `AutomaticKeepAliveClientMixin` 保留，防止 sliver 回收导致选区断裂；取消选择即释放缓存。它还负责绘制选区高亮，并把段落自带的高亮设为透明。选中的每一行会合并成一条色带，并以该行最宽的字体段作为高度。遇到回退字体渲染的标点时，色带也保持同一高度。 |

---

## samples/

| 文件 | 作用 |
|---|---|
| `readvibe-demo.txt` | 演示用示例书。三章短文本用于手动走通导入、阅读与退出续读流程。 |

---

## tool/

| 文件 | 作用 |
|---|---|
| `check_release_package.py` | 发布包校验脚本。核对 PDFBox 依赖的 SIKE 数据表与类、Picnic 裁剪残留、OCR 模型与单一 ABI（`arm64-v8a`），并逐字节比对宋体与楷体两个内置字库。 |
| `draw_launcher_icon.py` | 图标生成脚本。用贝塞尔路径绘制 1024 母版，`--install` 同时导出五档 mipmap 与自适应前景，全部尺寸从同一张 4096 渲染降采样，底色与 `colors.xml` 逐字节一致。 |

## design/

| 文件 | 作用 |
|---|---|
| `readvibe-icon.png` | 图标 1024 母版，由 `tool/draw_launcher_icon.py` 生成，用于商店素材与设计参考。 |
| `README.md` | 图标生成流程说明。记录出图命令、三处输出的用途与底色同步要求。 |

---

## 命名与协作速查

- **协议通道**：`com.readvibe.app/` 前缀下的 `incoming_file`、`book_picker`、`system_text_actions`、`document_parser`、`app_update`、`book_export`、`pdf_renderer`、`biometric`、`motion`、`storage_vault`、`reader_ergonomics` 分别承载平台能力；`reader_window` 由阅读窗口协调器访问。
- **文档级不变量**：正文与解析全部本地执行；章节编辑只改私有副本；导出位置由用户经系统界面选择；签名材料不入库。
- **worker 闭包**：交给 `Isolate.run` 的闭包一律写在顶层或类级函数里，参数只收可传递的值。写在方法体内会与该方法的捕获上下文共用，凡是那里放着的回调、Future、Timer 或界面状态都会被一起发送，AOT 正式包因此抛 `Illegal argument in isolate message`，且只在真机或模拟器的 release 构建上暴露。
- **版本约定**：当前公开版本系列为 `0.8.X`，Android 内部构建号同步递增，唯一来源为 `pubspec.yaml`；release 构建缺 `key.properties` 即失败。
- **发布包**：正式包必须放到 `D:\0_Study\0_Stdio\0_Codex_work\1.ReadVibe_Project\dist`，按 `ReadVibe-Android-v<公开版本>-arm64-v8a.apk` 命名。
- **改动确认**：用 VS Code 连接的 Android 模拟器直接运行即可。
