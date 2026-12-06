# iOS 安装手册（无 Mac、无付费开发者账号）

适用设备：**iPhone 15 Pro / iOS 18**、**iPad Pro 2024（M4）/ iPadOS 18 或 26**。

## 先说结论

| 方案 | 能否免签名 | 有效期 | 需要电脑 | 推荐度 |
|---|---|---|---|---|
| TrollStore | ✅ 免签名 | 永久 | 不需要 | ❌ **不适用**：只支持 iOS ≤ 17.0 |
| **SideStore** | ❌ 用你的 Apple ID 签 | 7 天，**自动续签** | 仅首次 | ★★★★★ |
| Sideloadly | ❌ 同上 | 7 天，手动续签 | 每次 | ★★★ |
| AltServer (Windows) | ❌ 同上 | 7 天，同网自动续签 | 电脑常开 | ★★★☆ |
| TestFlight / App Store | — | — | — | 需付费账号 / 过审 |

> iOS 不存在「不签名安装」。所有工具都在用你的 Apple ID 申请免费证书后签名，区别只是自动化程度。

## 推荐：SideStore

1. Windows 装 **iTunes**（微软商店版）与 **SideStore 的 Windows 工具**（含 `jitterbugpair`）。
2. 生成配对文件 `pairingFile.plist`（同机生成，一次性）。
3. 手机装 SideStore 的 Stub，用 Sideloadly 把 SideStore 本体签进去（首次需要数据线）。
4. SideStore 里导入配对文件，之后它用 WireGuard 本地回环自签续签。
5. 把 `Shiori-unsigned.ipa` 用 AirDrop / 文件 App 传给手机，在 SideStore 里打开安装。

**iPhone 与 iPad 各做一次**，两台设备各自 7 天周期，互不影响。

## 兜底：Sideloadly（手动，7 天一次）

```
1. 装 iTunes（提供 Apple 驱动）
2. 装 Sideloadly
3. iPhone/iPad：设置 → 隐私与安全性 → 开发者模式 → 打开（需重启）
4. 拖入 ipa，填自己的 Apple ID（App-specific password 可留空，等它提示）
5. 手机上：设置 → 通用 → VPN与设备管理 → 信任该开发者
6. 打开 App
```

## 已知限制（免费证书）

- **7 天过期**：到期后 App 打不开，重签即可。**只要不卸载，书库/进度/下载都还在。**
- **同时最多 3 个自签 App**；**每周最多 10 个 App ID** → Bundle ID `io.shiori` 一旦确定不要再改。
- **无推送、无 iCloud、无 App Groups、无分享扩展**。同步只能走 WebDAV 或手动导出备份。
- 首次启动后 7 天内尽量导出一次备份（App 内「设置 → 备份」）。

## 排错

| 现象 | 原因 | 处理 |
|---|---|---|
| 安装时提示 "Unable to install" | 设备未信任 / 描述文件冲突 | 先删旧版同 Bundle ID 的 App，重启设备重试 |
| 打开即闪退 | 证书被吊销或已过期 | 重新签名 |
| 提示 "developer mode disabled" | 开发者模式未开 | 设置 → 隐私与安全性 → 开发者模式 |
| 第 4 个 App 装不上 | 免费账号 3 个上限 | 删掉不用的自签 App |
