# 松果盒 PineBox

> 把刷到的抖音好视频像松果一样囤进自己的树洞 —— 无水印保存、离线回放、纯本机、不上传。

一个纯自用的 iOS App：在抖音里「分享 → 复制链接」，回到松果盒粘贴解析，视频即以无水印 MP4 保存到 App 内置播放库，随时离线回放。不上传、不发布、不做二次传播。

## 它能做什么

- 粘贴整段分享文案（自动从文案里提取链接），解析无水印播放地址
- 下载队列 + 实时进度，完成后自动生成竖版封面缩略图与时长
- 内置播放器（AVPlayer：进度、倍速、AirPlay 全都有）
- 收藏标记、搜索、按收藏筛选、删除
- 存储统计与一键清空
- 解析备用通道：内置解析失效时，可在设置里配置自定义解析 API（返回 JSON，自动寻找视频直链）

## 技术图景

| 部件 | 实现 |
| --- | --- |
| UI | SwiftUI（iOS 16+，深色影院风，SF Symbols 图标） |
| 解析 | 纯客户端：短链 302 → iesdouyin share 页 `_ROUTER_DATA` → `play_addr`（playwm 改 play 即无水印） |
| 下载 | URLSessionDownloadDelegate，串行队列，进度回调 |
| 存储 | 视频存 App 沙盒 Documents/Videos，元数据 JSON 持久化 |
| 封面 | AVAssetImageGenerator 本地生成（不依赖会过期的远程签名 URL） |
| 构建 | GitHub Actions（macOS runner）+ XcodeGen 生成工程 → 禁签名 ipa |

## 从代码到手机（Windows 全程可操作）

### 第 1 步：云端构建 ipa

1. 把本仓库推到你的 GitHub（首次推送到 main 分支会自动触发构建）
2. 打开仓库页 → Actions → `Build PineBox (unsigned ipa)` → 等待绿色对勾（约 3–5 分钟）
3. 在该次构建详情页底部 Artifacts 下载 `PineBox-ipa`，解压得到 `PineBox.ipa`

### 第 2 步：Sideloadly 签名安装（无需 Mac）

1. 电脑上安装 [Sideloadly](https://sideloadly.io/)（Windows 版）
2. 手机用数据线连电脑；若提示需要驱动，安装 iTunes（官网版，不要用 Microsoft Store 版）+ iCloud
3. 打开 Sideloadly：
   - 拖入 `PineBox.ipa`
   - Apple ID 框填你的 Apple ID（普通账号即可，免费开发者资格会自动附带）
   - 点 Start，输入 Apple ID 密码与二步验证码
4. 完成后手机上会出现「松果盒」图标

### 第 3 步：信任证书（首次安装一次即可）

手机上：设置 → 通用 → VPN 与设备管理 → 找到你的 Apple ID 证书 → 点「信任」。

### 第 4 步：7 天续签

免费个人签名的有效期是 7 天，到期后 App 会无法打开。两种姿势：

- **简单姿势**：到期后手机连电脑，Sideloadly 重跑一遍即可（数据不会丢，视频都还在）
- **自动姿势**：改用 [AltStore](https://altstore.io/) 侧载。手机和电脑在同一 Wi-Fi 时，AltServer 会在后台自动续签，基本可以忘掉这件事

> 提示：一个免费 Apple ID 最多同时签 3 个 App、10 个 App ID，自用一个松果盒绰绰有余。

## 常见问题

**解析失败提示「抖音接口可能已更新」？**
抖音解析链路偶尔会变。当前版本实测链路（2027-01 验证）为 share 页 `_ROUTER_DATA` 方案。若失效，先到设置里开启「自定义解析 API」兜底（可用任意公开的抖音解析接口，模板填 `https://接口地址?url={url}`），或等待解析器更新。

**下载到一半失败？**
检查网络；带签名的 CDN 地址有时效（数小时），重新解析一次即可拿到新地址。

**App 打开闪退/提示不受信任？**
证书过期（见续签）或未做「信任证书」步骤。

**视频会占多少空间？**
一条 1–3 分钟的抖音视频约 10–60 MB。设置页可看总占用并一键清空。

## 目录结构

```
pinebox/
├── project.yml                  # XcodeGen 工程定义
├── .github/workflows/build.yml  # 云构建流水线
└── PineBox/
    ├── PineBoxApp.swift         # 入口
    ├── Theme.swift              # 深色影院主题
    ├── Core/
    │   ├── DouyinParser.swift   # 解析器（内置 + 自定义 API 兜底）
    │   ├── DownloadManager.swift# 下载队列
    │   ├── LibraryStore.swift   # 本地库持久化
    │   └── ThumbnailMaker.swift # 封面/时长提取
    ├── Models/SavedVideo.swift  # 数据模型
    └── Views/                   # 主页 / 卡片 / 播放页 / 添加弹层 / 设置
```

## 使用声明

本项目仅供个人离线观看与学习，请尊重创作者著作权：不二次传播、不搬运、不商用；本 App 不收集不上传任何数据。
