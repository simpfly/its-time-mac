# 更新日志 (Changelog)

本项目所有重要变更均记录于此文件。格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.0.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [Unreleased]

### 修复
- 时间轴悬浮卡片与事件日志优先显示链接网页标题（[`79d8a60`](https://github.com/simpfly/its-time-mac/commit/79d8a60)）。

---

## [1.1.0] - 2026-12-03

### 新增
- **链接元信息原生解析**：新增 `LinkMetadataService`，支持自动读取链接网页标题与网站图标（Favicon），并在快速创建、任务编辑与任务列表中同步展示（[`b86c4c9`](https://github.com/simpfly/its-time-mac/commit/b86c4c9)）。
- **UI 与解析增强**：新增计划任务议程行组件（`PlannedAgendaRowView`），增强自然语言时间解析、快速创建面板及任务提示弹窗体验，并同步更新主窗口、菜单栏、偏好设置与屏幕时间统计界面（[`b86c4c9`](https://github.com/simpfly/its-time-mac/commit/b86c4c9)）。
- **官网与宣传资源**：
  - 在官网（`docs/index.html`）新增功能对比模块、中英文切换、Open Graph 标签、Release 直链下载以及功能卡片悬停交互模拟（[`85ca60d`](https://github.com/simpfly/its-time-mac/commit/85ca60d)、[`247729f`](https://github.com/simpfly/its-time-mac/commit/247729f)）。
  - 新增 App Store 静态及动态宣传截图生成脚本与中英文截图资源（[`b86c4c9`](https://github.com/simpfly/its-time-mac/commit/b86c4c9)）。

### 测试
- 补充链接元信息、自然语言解析、长效特性、屏幕时间统计、休眠唤醒防护及触发计算等单元测试（[`b86c4c9`](https://github.com/simpfly/its-time-mac/commit/b86c4c9)）。

---

## [1.0.0] - 2026-11-29

### 新增
- **核心定时与自动化引擎**：支持倒计时、每日定时、循环间隔与单次定时四种触发模式，以及文本提示、声音通知、播放音频、打开链接四种到期动作（[`fdf1022`](https://github.com/simpfly/its-time-mac/commit/fdf1022)）。
- **偏好设置与智能避让**：新增偏好设置面板、临时免打扰模式、全屏/会议状态自动避让、音频文件托管及屏幕时间统计数据目录迁移（[`b1d6f7e`](https://github.com/simpfly/its-time-mac/commit/b1d6f7e)）。
- **全局快捷提醒**：支持可配置的全局快捷键快速创建提醒（[`c4e7ae2`](https://github.com/simpfly/its-time-mac/commit/c4e7ae2)）。
- **语音播报与事件时间带**：新增任务语音播报功能，并在统计视图中集成已发生事件时间带，优化事件统计比例与对齐（[`8c6107b`](https://github.com/simpfly/its-time-mac/commit/8c6107b)、[`92a597d`](https://github.com/simpfly/its-time-mac/commit/92a597d)）。

### 优化
- **视觉与交互体验**：
  - 美化倒计时看板与计划任务卡片，精简冗余标签并支持悬停微操作（[`c281f92`](https://github.com/simpfly/its-time-mac/commit/c281f92)）。
  - 优化玻璃质感与通透度，消除多层 `Material` 叠加发灰问题；优化关于页并修复通知窗口圆角（[`12b03a0`](https://github.com/simpfly/its-time-mac/commit/12b03a0)、[`6beaffc`](https://github.com/simpfly/its-time-mac/commit/6beaffc)）。
  - 精细化打磨动作下拉菜单：精确宽度对齐、动态箭头切换、整卡覆盖与紧贴咬合布局，并消除 I 型光标穿透问题（[`f30471b`](https://github.com/simpfly/its-time-mac/commit/f30471b)、[`e9a307e`](https://github.com/simpfly/its-time-mac/commit/e9a307e)、[`9e28272`](https://github.com/simpfly/its-time-mac/commit/9e28272)、[`0620f94`](https://github.com/simpfly/its-time-mac/commit/0620f94)、[`1552071`](https://github.com/simpfly/its-time-mac/commit/1552071)、[`a38a323`](https://github.com/simpfly/its-time-mac/commit/a38a323)、[`1ce2e94`](https://github.com/simpfly/its-time-mac/commit/1ce2e94)、[`a4c964b`](https://github.com/simpfly/its-time-mac/commit/a4c964b)）。
  - 优化屏幕时间统计、悬浮提示 UI 与触发统计逻辑，并将日期翻页按钮对称置于日期两侧（[`ecde158`](https://github.com/simpfly/its-time-mac/commit/ecde158)、[`009b7ee`](https://github.com/simpfly/its-time-mac/commit/009b7ee)）。

### 修复
- 修复焦点链野指针引起的意外关闭崩溃，并更新屏幕时间统计与图标资源（[`eb3e816`](https://github.com/simpfly/its-time-mac/commit/eb3e816)）。
- 修复锁屏时未立即刷新任务周期导致的解锁后误触发问题（[`5bcc40e`](https://github.com/simpfly/its-time-mac/commit/5bcc40e)）。
- 重构音频预告弹窗并增加调度引擎超期兜底逻辑（[`b415d91`](https://github.com/simpfly/its-time-mac/commit/b415d91)）。
- 修复时间轴事件节点手动执行不计入统计事件的问题（[`7f2aa68`](https://github.com/simpfly/its-time-mac/commit/7f2aa68)）。
- 修复统计历史时间带排布顺序（事件在前、当前时间在后）以及悬浮提示气泡、比例时间带文字截断问题（[`c66e232`](https://github.com/simpfly/its-time-mac/commit/c66e232)、[`c011aa6`](https://github.com/simpfly/its-time-mac/commit/c011aa6)）。
- 修复提醒确认流程与偏好设置相关问题（[`c4e7ae2`](https://github.com/simpfly/its-time-mac/commit/c4e7ae2)）。

### 变更与文档
- 项目正式更名为 **It's Time**（仓库 `its-time-mac`），更新应用图标与配置，并移除默认每日例会与番茄钟预设（[`0ab59c8`](https://github.com/simpfly/its-time-mac/commit/0ab59c8)、[`b06f0c7`](https://github.com/simpfly/its-time-mac/commit/b06f0c7)、[`63ee42e`](https://github.com/simpfly/its-time-mac/commit/63ee42e)）。
- 重写 `README.md` 并持续更新轻量实机展示图与官网首页样机预览（[`d6a1994`](https://github.com/simpfly/its-time-mac/commit/d6a1994)、[`e9d583a`](https://github.com/simpfly/its-time-mac/commit/e9d583a)、[`246fc59`](https://github.com/simpfly/its-time-mac/commit/246fc59)、[`a55978a`](https://github.com/simpfly/its-time-mac/commit/a55978a)、[`b0eaa28`](https://github.com/simpfly/its-time-mac/commit/b0eaa28)、[`8aa1204`](https://github.com/simpfly/its-time-mac/commit/8aa1204)、[`063daa1`](https://github.com/simpfly/its-time-mac/commit/063daa1)）。

[Unreleased]: https://github.com/simpfly/its-time-mac/compare/v1.1.0...HEAD
[1.1.0]: https://github.com/simpfly/its-time-mac/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/simpfly/its-time-mac/releases/tag/v1.0.0
