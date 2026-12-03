# 余白记账 · Yubai

为 iPhone 15 Pro Max / iOS 18.1.1 设计的本地记账 App。

**付款详情 → 控制中心「余白记账」→ 自动识别 → 编辑补充 → 保存。**

所有识别、账本、预算和搜索均在手机本地运行，无账号、无广告、无云端 AI。每笔截图先成为草稿，点击保存后才计入收支。

## 目录

| 目录 | 内容 |
| --- | --- |
| `App/` | SwiftUI 主程序、文字识别、快捷指令入口 |
| `Packages/BookkeepingCore/` | 账务模型、SQLite、本地解析、搜索和测试 |
| `Widget/` | 桌面小组件 |
| `Config/` | 应用配置与共享权限 |
| `scripts/` | macOS 构建、安装包校验脚本 |
| `docs/` | 使用、构建及签名说明 |
| `delivery/` | 下载到本地的 IPA、构建报告 |
| `.cache/`、`temp/` | 本地工具缓存、临时文件，不提交 |

## 开发与构建

GitHub Actions 使用 macOS + Xcode 16.4：先运行核心单元测试，再生成 Xcode 工程、执行模拟器编译及 UI 验证、构建 iPhone ARM64 应用并打包 IPA。

```sh
swift test --package-path Packages/BookkeepingCore
brew install xcodegen
xcodegen generate
bash scripts/build-ipa.sh
```

生成的 `余白记账.ipa` 为**待签名安装包**，由使用者自己的签名软件签名；具体共享权限见 [签名说明](docs/SIGNING.md)。

首次设置及控制中心快捷指令步骤见 [使用指南](docs/USER_GUIDE.md)。

1.1.0 修复历史账目不在最近记录、关闭丢弃草稿、重复账单强制拦截与删除入口不明显的问题。确认页精简并增加按钮阴影；快捷指令直接打开草稿，配置中必须包含「截屏」，不再要求打开 URL。功能参考见 [千万记账调研](docs/REFERENCE_REVIEW.md)。

1.1.1 将删除统一为原生左滑并支持撤销；修正草稿反复打开的页面状态与导航。统计排序移到后台预计算，合并重复刷新，缓存数据库快照与日期格式，减少小组件写入；原图仅展开后异步加载缩略图，阴影只作用于背景。

原始个人付款截图不提交到仓库、不打包进 App。测试使用脱敏的合成文本样例。
