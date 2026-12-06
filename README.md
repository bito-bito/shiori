# 栞 / Shiori

漫画 + 轻小说聚合阅读器。一个搜索框同时搜两类内容，按「同一部作品」跨源归并。
**不含任何内容源**——源由用户自行导入（JS 脚本 / 规则 JSON / 本地 / WebDAV）。

- 目标平台：iPhone、iPad（无 Mac，iOS 由 GitHub Actions 构建）
- 状态：**M0（空壳）**，只验证「CI 能出包 → 手机能装能跑」
- 规划书：[docs/PLAN.md](docs/PLAN.md) · 源规范：[docs/SOURCE_SPEC.md](docs/SOURCE_SPEC.md) · 安装：[docs/IOS_INSTALL.md](docs/IOS_INSTALL.md)

## 在手机上先看一眼（Web 预览，无需签名）

```powershell
powershell -ExecutionPolicy Bypass -File tools/preview.ps1
```

启动后终端会打印局域网地址（形如 `http://192.168.x.x:8080`）。
iPhone / iPad 用 **Safari** 打开该地址 → 分享 → **添加到主屏幕**，即可像 App 一样全屏运行。

> 同一份 Dart 代码，不是另一个工程。用于在真机上验证布局、字体、滚动，以及快速给设计反馈。
> 若手机打不开：Windows 防火墙拦了入站 8080，需要放行 `node.exe` 或端口。

## 拿到 ipa

1. 推到 GitHub，`Actions → ios-ipa` 自动跑（首次约 6–10 分钟）。
2. 跑完在 Artifacts 里下 `Shiori-unsigned-ipa`；打 tag（`v0.1.0`）会自动挂到 Release。
3. 按 [docs/IOS_INSTALL.md](docs/IOS_INSTALL.md) 签名安装。

## 本地构建（可选，需要 Flutter）

```bash
flutter create --platforms=ios --org io --project-name shiori .
flutter pub get
flutter test
flutter build ios --release --no-codesign   # macOS
flutter build windows --release             # Windows 陪跑端
```

## 目录

```
lib/            应用代码（M0 只有一个外壳页）
test/           测试
docs/           规划、源规范、安装手册
.github/        iOS 构建流水线
```
