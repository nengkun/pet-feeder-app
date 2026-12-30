# 宠物喂食器 · 手机端 APP

> 南京邮电大学通达学院 毕业设计《自动喂食与远程管控相结合的宠物喂食系统设计与实现》配套手机端程序
> 技术栈：Flutter 3.27（Dart 3.6）+ MQTT + Material 3

## 一、功能对照任务书

| 任务书要求 | APP 中的实现 |
| --- | --- |
| 通过 WiFi 联接手机 | 手机与下位机（ESP8266/ESP32）接入同一 MQTT 服务器，通过 WiFi 双向通信；支持配置服务器地址、端口、设备编号 |
| 显示设置的状态 | 首页实时显示：水位百分比、余粮重量(g)、红外检测（宠物靠近 / 正在进食）、食盒门状态、WiFi 信号、IP |
| 开启和关闭食盒的门 | 首页「食盒门」卡片上的开关，远程下发开门 / 关门指令 |
| 设置喂食时间 | 「定时」页可增删改定时计划（时间 + 份数）、单独启用/禁用、一键同步到设备 |
| 喂食过程自动添加食物 | 到点由下位机执行出粮；APP 同时支持「立即喂食」手动下发份数 |
| 传感器数据监测与分析 | 水位/余粮下限报警（低于阈值标红）、今日喂食次数/份数/总克数统计、喂食历史记录 |

另外提供 **演示模式**：没有接硬件时在本地模拟水位下降、余粮消耗、红外触发、开门动作和定时出粮，方便中期检查/答辩演示界面。

## 二、目录结构

```
lib/
├── main.dart                     入口 + 主题 + 中文本地化
├── models/models.dart            数据模型（DeviceState / FeedingSchedule / FeedRecord）
├── services/feeder_service.dart  核心服务：MQTT 收发、演示模拟、本地持久化、指令下发
└── pages/
    ├── root_page.dart            底部导航（状态 / 定时 / 记录 / 设置）
    ├── home_page.dart            首页：状态四宫格 + 立即喂食 + 今日统计 + 最近记录
    ├── schedule_page.dart        定时喂食计划管理
    ├── history_page.dart         喂食记录
    └── settings_page.dart        连接配置、阈值配置、通信协议说明

firmware/pet_feeder_esp/          下位机固件示例（ESP8266/ESP32 通用 .ino + 接线说明）
tools/mock_feeder.py              电脑端模拟喂食器（零依赖，无硬件时联调用）
test/                             单元/界面测试（flutter test）
test_live/mqtt_live_test.dart     实机模式 MQTT 端到端联调测试（需联网）
```

## 三、通信协议（对接下位机用）

MQTT 主题（`{deviceId}` 默认 `feeder01`，可在设置页修改）：

| 方向 | 主题 | 说明 |
| --- | --- | --- |
| 设备 → APP | `petfeeder/{deviceId}/status` | 状态上报（建议 1~2 秒一次） |
| APP → 设备 | `petfeeder/{deviceId}/cmd` | 控制指令 |
| 设备 → APP | `petfeeder/{deviceId}/event` | 喂食完成事件 |

### 1. 状态上报 JSON（设备 → APP）

```json
{
  "online": true,
  "water": 68,            // 水位百分比 0~100
  "weight": 520,          // 余粮重量 g
  "ir": false,            // 红外：true=检测到宠物靠近
  "door": "closed",       // "open" / "closed"
  "feeding": false,       // 是否正在出粮
  "rssi": -56,            // WiFi 信号 dBm
  "ip": "192.168.1.23",
  "lastFeed": "2026-12-30 08:00"
}
```

### 2. 控制指令 JSON（APP → 设备）

```json
{"cmd":"feed","portions":1}                       // 立即喂食 N 份
{"cmd":"door","action":"open"}                    // 开/关食盒门：open / close
{"cmd":"schedule","items":[{"time":"08:00","portions":1,"enabled":true}]}   // 下发定时计划
{"cmd":"config","waterMin":20,"weightMin":100,"gramsPerPortion":20}         // 下发阈值与每份克数
{"cmd":"sync"}                                    // 请求设备重发一次状态
```

### 3. 喂食事件 JSON（设备 → APP）

```json
{"type":"fed","portions":1,"source":"schedule"}
```

`source` 为 `schedule` 时记录显示「定时喂食」，否则显示「手动喂食」。

### 4. 下位机对接建议

- 公共测试服务器：`broker.emqx.io:1883`（无需账号）；也可用本地 Mosquitto / EMQX，把地址改成电脑局域网 IP。
- ESP8266 推荐库：`PubSubClient`；ESP32 可用 `PubSubClient` 或 `MQTT`。
- 设备连接后先订阅 `petfeeder/feeder01/cmd`，再定时向 `petfeeder/feeder01/status` 发布状态 JSON。
- 收到 `feed` 指令：驱动舵机/步进电机出粮，出粮完成后向 `event` 主题发 `{"type":"fed",...}`。
- 完整固件示例见 `firmware/pet_feeder_esp/`（含接线表、称重标定、库清单）。

## 3.5 无硬件联调（模拟下位机）

`tools/mock_feeder.py` 是电脑端的模拟喂食器，**零依赖**（只用 Python 标准库，不用装 paho 等任何包）：

```bash
python tools/mock_feeder.py                 # 默认连 broker.emqx.io，设备号 feeder01
python tools/mock_feeder.py --id feeder01 --host 192.168.1.10
```

它会每秒上报状态、响应 APP 的开门/喂食/定时/阈值指令，并在出粮后回报 `fed` 事件。
联调步骤：先运行脚本 → 手机 APP 设置页关闭「演示模式」→ 确认服务器/端口/设备编号一致 → 保存并连接。

自动联调测试（会自行启动模拟设备并连接真实 broker）：

```bash
flutter test test_live/mqtt_live_test.dart
```

## 四、编译与运行

### 方式 A：直接安装 APK
`build/app/outputs/flutter-apk/app-release.apk`，拷到安卓手机安装（需允许安装未知来源应用）。

### 方式 B：用 Android Studio 打开工程
1. 安装 Flutter SDK（3.27.x）与 Android Studio。
2. `File → Open` 选择本工程目录 `petfeeder_app`。
3. 等待 Gradle 同步完成后，连接手机或启动模拟器，点击 Run。

### 方式 C：命令行
```bash
flutter pub get
flutter build apk --release
```

## 五、使用说明

1. 首次打开默认为 **演示模式**（右上角显示「演示模式」），可直接体验全部界面与交互。
2. 接真实硬件时：设置页关闭「演示模式」→ 填写 MQTT 服务器地址/端口/设备编号 → 点「保存并连接」。
3. 阈值（水位下限、余粮下限、每份克数、粮仓容量）在设置页修改后点「保存并同步到设备」。

## 六、参考开源项目

界面与通信思路参考了 GitHub 开源项目 [menezmethod/pet_feeder_esp_ui](https://github.com/menezmethod/pet_feeder_esp_ui)（MIT License，Flutter + MQTT 宠物喂食器控制），在其「手动喂食 + 定时计划 + MQTT」基础上按任务书要求扩展了水位、重量、红外检测、食盒门控制、报警阈值、喂食记录、演示模式等功能，并重写了界面与状态管理。
