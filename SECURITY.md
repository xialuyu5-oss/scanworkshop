# 安全政策（Security Policy）

[English](#english)

## 支持的版本

目前仅针对最新发布的次版本分支提供安全修复。建议用户始终更新到最新修复版本。

| 版本 | 支持状态 | 说明 |
| --- | :---: | --- |
| `0.1.x`（最新修复版） | ✓ | 接收安全修复 |
| `<= 0.1.0` | ✗ | 受已披露漏洞影响，建议升级（见下方安全公告） |

## 报告安全漏洞

如果您发现安全漏洞或隐私边界缺陷，请**不要**在公开的 GitHub Issue 或讨论区直接披露细节，以免在修复发布前扩大影响。

请通过以下任一私密渠道提交报告：

1. **GitHub Security Advisories（优先）**：通过仓库的私有漏洞报告入口提交：`https://github.com/xialuyu5-oss/scanworkshop`
2. **安全联系邮箱**：xialuyu5@gmail.com

请在报告中尽量提供：

- 受影响的版本号、操作系统与设备类型；
- 清晰可复现的步骤、样本条件或概念验证；
- 问题可能造成的风险说明（例如敏感内容泄露、越权读取或崩溃）。

我们将在 72 小时内 确认收到您的报告，并在评估后与您同步修复进度与公告时间线。

## 安全设计原则摘要

ScanWorkshop 以本地离线与最小权限为基本设计约束：

- **本地处理，不联网**：图像解码、找边裁剪、滤镜渲染、PP-OCRv5 文字识别与 PDF 生成全部在设备本地完成，不上传文档或图像。
- **无遥测与无账号**：不集成广告、使用统计或崩溃上报 SDK，不要求注册或登录；文档仅在用户主动导出或调用系统分享时离开应用。
- **最小权限与备份隔离**：Android 主清单未声明 `INTERNET` 权限，仅保留相机权限；应用内部文档库与 SQLite 数据库应排除在系统自动云备份之外。

## 已知安全公告

- [SWSA-2026-001：裁剪与并发操作竞态可能导致已裁剪内容进入导出文件](docs/security/advisory-2026-001-crop-text-layer.md)

---

<a id="english"></a>

# Security Policy

## Supported Versions

Security updates are provided for the latest patch release on the active minor branch. Users are advised to upgrade promptly when fixes are released.

| Version | Supported | Notes |
| --- | :---: | --- |
| `0.1.x` (latest patch) | ✓ | Receives security fixes |
| `<= 0.1.0` | ✗ | Affected by published advisories; upgrade recommended |

## Reporting a Vulnerability

If you discover a security issue or privacy boundary violation, please **do not** disclose details in public GitHub issues or discussions before a fix is available.

Please report vulnerabilities privately via either channel below:

1. **GitHub Security Advisories (preferred)**: `https://github.com/xialuyu5-oss/scanworkshop`
2. **Security email**: xialuyu5@gmail.com

When submitting a report, please include:

- Affected version, platform and device details;
- Clear reproduction steps or a minimal proof of concept;
- A summary of the potential impact (such as unintended content disclosure or crash).

We aim to acknowledge reports within 72 hours and will coordinate fix verification and disclosure timing with you.

## Security Design Summary

ScanWorkshop is built around offline processing and minimal privileges:

- **Offline by design**: Image decoding, perspective cropping, filtering, PP-OCRv5 OCR and PDF generation run entirely on-device without remote servers.
- **No telemetry or accounts**: No ads, analytics or crash-reporting SDKs, and no user accounts. Documents leave the app only when explicitly exported or shared by the user.
- **Minimal permissions and backup isolation**: The Android release manifest omits `INTERNET` and requests only camera access; stored documents and databases are designed to be excluded from cloud backup.

## Security Advisories

- [SWSA-2026-001: Crop Race Conditions Can Include Cropped-Out Content in Exported Files](docs/security/advisory-2026-001-crop-text-layer.md)
