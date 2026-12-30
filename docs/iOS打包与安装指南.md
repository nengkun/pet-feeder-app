# iPhone（iOS）版打包与安装指南

## 本次已完成（方案 B 第 1、2 步已由电脑自动做完）

- GitHub 仓库（公开）：https://github.com/nengkun/pet-feeder-app
- 云端构建记录：https://github.com/nengkun/pet-feeder-app/actions （工作流 `Build iOS IPA (unsigned)`，本次已成功）
- 构建产物已下载到：`E://(通达)学弟毕设//宠物喂食器-iOS未签名.ipa`（23.6MB，未签名）
- 以后改了代码要重新出包：把新代码 push 到该仓库 → Actions → Build iOS IPA (unsigned) → Run workflow → 等 4 分钟左右 → 下载 Artifacts 里的 `pet-feeder-ios-ipa.zip`

**你只需要做最后一步（方案 B 第 3 步）：用爱思助手签名并装到 iPhone**，见下文「第 3 步」。

---

## 先说结论

- 苹果的规则：iOS 应用**必须在 macOS + Xcode 上编译签名**，Windows 上无法直接生成能装的 iOS 包。这是苹果的限制，不是代码问题。
- 但本工程是 Flutter 写的，**同一套代码已经加好了 iOS 平台支持**（`ios/` 目录、中文应用名「宠物喂食器」、本地网络权限、全套 iOS 图标），不需要重写任何代码。
- 三条路，按你的条件选：

| 方案 | 需要什么 | 大致耗时 | 签名有效期 |
| --- | --- | --- | --- |
| **A 借/用 Mac 直连手机（最稳最简单）** | 一台 Mac（学校机房/实验室/同学）+ 免费 Apple ID | 10 分钟 | 免费 ID 7 天，到期重装 |
| **B 没有 Mac：GitHub 云构建 + Windows 爱思助手签名** | GitHub 账号 + 本 Windows 电脑 + 免费 Apple ID | 20~30 分钟 | 免费 ID 7 天，到期重签 |
| C 苹果开发者账号 TestFlight | $99/年 Apple Developer | — | 1 年，可邀请老师同学测试 |

> 免费 Apple ID 签名 7 天过期是苹果对个人免费开发者的统一限制，所有同学用免费账号都一样；毕设期间到期重新签一次即可。

---

## 方案 A：有 Mac（最简单，推荐）

1. 把工程目录 `E:\petfeeder_app` 拷到 Mac（U 盘 / 网盘均可）。
2. Mac 上安装 Flutter SDK（3.27.1）和 Xcode（App Store 装，首次打开要装组件）。
3. 终端执行：
   ```bash
   cd petfeeder_app
   flutter pub get
   open ios/Runner.xcworkspace
   ```
4. Xcode 左侧选 **Runner** → **Signing & Capabilities** → **Team** 里选「Add Account…」登录你的 Apple ID（免费账号即可，会自动生成 Personal Team）。
   - 如果提示 Bundle Identifier 被占用，把 `com.tongda.petFeederApp` 改成比如 `com.tongda.petFeederApp2026`（改完下面两处保持一致即可）。
5. iPhone 用数据线连 Mac，Xcode 顶部设备选择你的 iPhone，点 ▶ Run。
6. 手机上：
   - 设置 → 通用 → **VPN与设备管理** → 点你的 Apple ID → **信任**
   - iOS 16 及以上还要：设置 → 隐私与安全性 → **开发者模式** → 打开 → 重启手机
7. 桌面出现「宠物喂食器」图标即完成。7 天后过期，重新 Run 一次即可。

---

## 方案 B：没有 Mac（Windows 也能做出 IPA）

### 第 1 步：把工程传到 GitHub（只需一次）

1. 注册/登录 github.com，右上角 **New repository** → 仓库名如 `pet-feeder-app` → 选 **Public**（公开仓库才能免费使用 macOS 构建机）→ Create。
2. 在本机打开 Git Bash，进入工程目录执行（把 `<你的用户名>` 换成你的 GitHub 用户名）：
   ```bash
   cd /e/petfeeder_app
   git init
   git add .
   git commit -m "pet feeder app"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/pet-feeder-app.git
   git push -u origin main
   ```
   提示输入密码时，密码要填 GitHub 的 **Personal Access Token**（GitHub → Settings → Developer settings → Personal access tokens → Tokens (classic) → Generate new token，勾选 `repo`）。

> 工程里已经放好了 `.github/workflows/build-ios.yml`，推上去就能用，不需要再配置。

### 第 2 步：在 GitHub 上点一下，云端自动编译出 IPA

1. 打开你的仓库页面 → 顶部 **Actions** 标签 → 左侧点 **Build iOS IPA (unsigned)** → 右侧 **Run workflow** → 再点绿色的 **Run workflow**。
2. 等 5~10 分钟（云端是真正的 macOS 机器，会自动装 Flutter、编译、打包）。
3. 运行变绿后点进去 → 页面底部 **Artifacts** 下载 `pet-feeder-ios-ipa.zip` → 解压得到 **`pet-feeder-unsigned.ipa`**。

### 第 3 步：Windows 上签名并装到 iPhone（免费 Apple ID 即可）

用 **爱思助手**（国内最常用，官网 i4.cn 下载；它会自动装 iTunes 驱动）：

1. iPhone 用数据线连电脑，手机上点「信任此电脑」。
2. 打开爱思助手 → **工具箱** → **IPA签名**。
3. 点「添加 IPA 文件」选刚解压的 `pet-feeder-unsigned.ipa`；点「添加 Apple ID」，输入你的 Apple ID 和密码（只在本机用于生成签名证书，不会上传）。
4. 点「开始签名」，等几分钟提示成功。
5. 选中签名后的 IPA → 点「安装到设备」（或把签名后的 ipa 用爱思助手「应用游戏 → 导入安装」装进手机）。
6. 手机上完成信任：
   - 设置 → 通用 → **VPN与设备管理** → 你的 Apple ID → **信任**
   - iOS 16 及以上：设置 → 隐私与安全性 → **开发者模式** → 打开 → 重启
7. 桌面出现「宠物喂食器」图标即完成。

> 替代工具：**Sideloadly**（Windows 版，流程类似：选 ipa → 填 Apple ID → Start → 输密码 → 安装）。爱思助手和 Sideloadly 二选一即可。

---

## 方案 C：有开发者账号（$99/年）

Xcode 里 Archive → 上传 App Store Connect → TestFlight 安装，有效期 1 年，可邀请老师和同学一起装。适合想长期使用或展示给多人时。

---

## 方案 D：马上就想在 iPhone 上看到界面（PWA 网页版）

网页版已经做好并部署：**用 iPhone 的 Safari 打开链接 → 底部「分享」→「添加到主屏幕」**，桌面就会出现「宠物喂食器」图标，点开全屏运行，和 App 基本一样。

- 适合：马上给老师/同学看界面、演示模式走流程。
- 限制：网页版只支持**演示模式**（本地模拟水位/重量/红外/开门/出粮）；接真实 ESP32 的实机 MQTT 模式请用上面的安装版 App。
- 网页版链接见交付说明；如果链接失效，也可以自己重新发布（工程已带 `web/` 与图标）。

---

## 已经为 iOS 做好的配置（工程里）

| 项目 | 内容 |
| --- | --- |
| iOS 工程 | `ios/`（Bundle ID `com.tongda.petFeederApp`，Flutter 3.27） |
| 应用显示名 | 宠物喂食器（`Info.plist`） |
| 本地网络权限 | `NSLocalNetworkUsageDescription` + `NSBonjourServices`：连局域网 MQTT 服务器 / ESP32 时 iOS 会弹「允许访问本地网络」，必须点允许 |
| 应用图标 | 已替换全套 iOS 图标（`ios/Runner/Assets.xcassets/AppIcon.appiconset`） |
| 云构建 | `.github/workflows/build-ios.yml`，Actions 里手动触发，产出未签名 IPA |

## iPhone 连 ESP32 时的注意点

1. 手机和 ESP32 连同一个 **2.4GHz** WiFi（iPhone 连 5G 热点、ESP32 只支持 2.4G，路由器要开双频或 2.4G 单独 SSID）。
2. 首次连接时 iOS 会弹「是否允许访问本地网络」→ 必须点**允许**；如果误点了不允许，去 设置 → 隐私与安全性 → 本地网络 → 打开「宠物喂食器」。
3. 若 MQTT 服务器是电脑上的 Mosquitto：APP 设置页服务器地址填电脑局域网 IP（如 192.168.1.10）；若用公共服务器 `broker.emqx.io:1883` 则不受影响。
