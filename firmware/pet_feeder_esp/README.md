# 下位机固件（ESP8266 / ESP32 通用）

`pet_feeder_esp.ino` 是配套 APP 的下位机示例固件，实现了任务书要求的全部硬件功能，并和 APP 使用同一套 MQTT 协议。

## 1. 需要修改的配置（文件顶部）

```cpp
const char *WIFI_SSID = "你的WiFi名称";     // 必须是 2.4GHz
const char *WIFI_PASS = "你的WiFi密码";
const char *MQTT_HOST = "broker.emqx.io";  // 与 APP 设置页一致
const uint16_t MQTT_PORT = 1883;
const char *DEVICE_ID  = "feeder01";       // 与 APP 设置页「设备编号」一致
```

## 2. 接线（以 ESP8266 NodeMCU 为例，ESP32 按注释里的引脚）

| 功能 | 模块 | 引脚（ESP8266） | 引脚（ESP32） | 说明 |
| --- | --- | --- | --- | --- |
| 余粮重量 | HX711 + 称重传感器 | DT→D2(GPIO4)，SCK→D1(GPIO5) | GPIO4 / GPIO5 | VCC 接 3.3V，GND 共地 |
| 水位检测 | 水位传感器（模拟输出） | A0 | GPIO34 | 输出 0~3.3V，代码线性换算 0~100% |
| 宠物检测 | 红外避障传感器 | D5(GPIO14) | GPIO14 | 低电平触发，可调电位器调灵敏度 |
| 食盒门 | SG90 舵机 | D6(GPIO12) | GPIO13 | 0°=关，90°=开 |
| 出粮机构 | SG90 舵机（或经驱动模块接电机） | D7(GPIO13) | GPIO12 | 每份 0°→180°→0° 转一圈出粮 |
| 蜂鸣器 | 有源蜂鸣器 | D8(GPIO15) | GPIO15 | 水位/余粮过低时报警 |
| 状态 LED | 板载 LED | D4(GPIO2) | GPIO2 | 联网常亮，报警时快闪 |

> 注意：ESP8266 的 D8(GPIO15) 上电时必须为低电平，蜂鸣器请用三极管驱动；舵机电源建议单独 5V 供电并与开发板共地，避免拉低电压导致重启。

## 3. 需要安装的库（Arduino IDE → 工具 → 管理库）

| 库 | 作者 | 版本 |
| --- | --- | --- |
| PubSubClient | Nick O'Leary | 2.8+ |
| ArduinoJson | Benoit Blanchon | 7.x |
| HX711 | bogde | 0.7+ |
| Servo | Arduino 内置 | — |

开发板选择：ESP8266 选「NodeMCU 1.0 (ESP-12E Module)」；ESP32 选「ESP32 Dev Module」。

## 4. 称重标定

1. 空秤上电，代码会自动 `tare()` 去皮。
2. 放一个已知重量（如 200g）的物体，串口看 `foodWeight` 读数。
3. 调整 `SCALE_CALIBRATION`（重量 = 读数 / 系数），直到显示值接近实际重量。
4. 若读数反向（越压越小），把 HX711 的 A+ / A- 两根线对调。

## 5. 工作逻辑

- 上电后连接 WiFi → 连接 MQTT → 订阅 `petfeeder/feeder01/cmd`，每秒上报一次状态 JSON。
- 收到 `feed`：按份数驱动出粮舵机，完成后向 `event` 主题回报 `{"type":"fed","portions":n,"source":"manual"}`，并更新余粮重量。
- 收到 `door`：舵机转到 0°/90°，并立即回报状态。
- 收到 `schedule`：把 APP 下发的定时计划存到数组（最多 8 条），用 NTP 对时（北京时间），到点自动出粮并回报 `source:"schedule"`。**断网时仍按本地时间执行**。
- 收到 `config`：更新水位下限、余粮下限、每份克数。
- 水位低于 `waterMin` 或余粮低于 `weightMin`：蜂鸣器每 5 秒响一次，LED 快闪；APP 首页对应卡片变红提示。
- 红外检测到宠物靠近时 `ir=true`，APP 显示「宠物靠近 / 正在进食」。

## 6. 没有硬件时怎么联调

用电脑运行 `../../tools/mock_feeder.py`（零依赖，只需 Python）：

```bash
python tools/mock_feeder.py
```

它会在电脑上模拟一台喂食器（水位、余粮、红外、开门、出粮、定时），然后在 APP 设置里关闭「演示模式」并连接同一个 MQTT 服务器即可联调。
