/*
 * 自动喂食与远程管控宠物喂食系统 —— 下位机固件（ESP8266 / ESP32 通用）
 * 南京邮电大学通达学院 毕业设计配套
 *
 * 功能：
 *   1. 连接 WiFi + MQTT，与手机 APP 双向通信（协议见 README.md）
 *   2. 采集水位（模拟量）、余粮重量（HX711 称重传感器）、红外（宠物靠近）
 *   3. 舵机控制食盒门开/关；舵机/电机出粮，支持远程手动喂食和本地定时喂食
 *   4. 本地 NTP 对时 + 定时计划执行（APP 下发后本地执行，断网也能按时喂）
 *   5. 水位/余粮低于阈值时蜂鸣器报警 + LED 闪烁；LED 常亮表示联网正常
 *
 * 依赖库（Arduino IDE 库管理器安装）：
 *   - PubSubClient   (Nick O'Leary)
 *   - ArduinoJson    (Benoit Blanchon, 7.x)
 *   - Servo          (Arduino 内置)
 *   - HX711          (bogde/HX711)
 *
 * 接线见同目录 README.md
 */

#include <Arduino.h>
#if defined(ESP8266)
#include <ESP8266WiFi.h>
#elif defined(ESP32)
#include <WiFi.h>
#endif
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include <Servo.h>
#include <HX711.h>
#include <time.h>

// ======================= 需要修改的配置 =======================
const char *WIFI_SSID = "你的WiFi名称";        // 仅支持 2.4GHz
const char *WIFI_PASS = "你的WiFi密码";
const char *MQTT_HOST = "broker.emqx.io";      // 与 APP 设置页保持一致
const uint16_t MQTT_PORT = 1883;
const char *DEVICE_ID = "feeder01";            // 与 APP 设置页「设备编号」一致

// ======================= 引脚定义 =======================
#if defined(ESP8266)
  #define PIN_HX_DT     4    // D2
  #define PIN_HX_SCK    5    // D1
  #define PIN_WATER     A0   // 水位传感器模拟输出
  #define PIN_IR        14   // D5 红外避障传感器（低电平触发）
  #define PIN_DOOR      12   // D6 食盒门舵机
  #define PIN_FEED      13   // D7 出粮舵机/电机驱动
  #define PIN_BUZZER    15   // D8 蜂鸣器
  #define PIN_LED       2    // D4 板载 LED
  #define WATER_ADC_MAX 1023
#elif defined(ESP32)
  #define PIN_HX_DT     4
  #define PIN_HX_SCK    5
  #define PIN_WATER     34   // ADC1 通道
  #define PIN_IR        14
  #define PIN_DOOR      13
  #define PIN_FEED      12
  #define PIN_BUZZER    15
  #define PIN_LED       2
  #define WATER_ADC_MAX 4095
#endif

// 食盒门舵机角度
const int DOOR_CLOSED_ANGLE = 0;
const int DOOR_OPEN_ANGLE = 90;

// 出粮舵机角度（每份转一圈出粮，按实际机构调整）
const int FEED_REST_ANGLE = 0;
const int FEED_WORK_ANGLE = 180;
const int FEED_WORK_MS = 500;   // 出粮动作保持时间
const int FEED_BACK_MS = 500;   // 回位时间

// 称重标定系数：用已知重量物体校准，重量 = 读数 / 系数
const float SCALE_CALIBRATION = 2280.0f;

// ======================= 全局变量 =======================
WiFiClient netClient;
PubSubClient mqtt(netClient);
Servo doorServo;
Servo feedServo;
HX711 scale;

struct ScheduleItem {
  uint8_t hour;
  uint8_t minute;
  uint8_t portions;
  bool enabled;
};
const int MAX_SCHEDULES = 8;
ScheduleItem schedules[MAX_SCHEDULES];
int scheduleCount = 0;

// 设备状态
float waterLevel = 0;      // 0~100 %
float foodWeight = 0;      // g
bool irDetected = false;
bool doorOpen = false;
bool feeding = false;
String lastFeedTime = "";

// 阈值配置
float waterMin = 20;
float weightMin = 100;
float gramsPerPortion = 20;

// 定时触发去重
int lastTriggerKey = -1;

String statusTopic, cmdTopic, eventTopic;
unsigned long lastPublish = 0;
unsigned long lastReconnect = 0;
unsigned long lastAlarm = 0;
unsigned long lastWifiTry = 0;
unsigned long lastWeightRead = 0;

// ======================= 工具函数 =======================
void publishEvent(int portions, const char *source) {
  JsonDocument doc;
  doc["type"] = "fed";
  doc["portions"] = portions;
  doc["source"] = source;
  char buf[128];
  size_t n = serializeJson(doc, buf);
  mqtt.publish(eventTopic.c_str(), (const uint8_t *)buf, n, false);
}

void publishStatus() {
  if (!mqtt.connected()) return;
  JsonDocument doc;
  doc["online"] = true;
  doc["water"] = round(waterLevel);
  doc["weight"] = round(foodWeight);
  doc["ir"] = irDetected;
  doc["door"] = doorOpen ? "open" : "closed";
  doc["feeding"] = feeding;
  doc["rssi"] = WiFi.RSSI();
  doc["ip"] = WiFi.localIP().toString();
  doc["lastFeed"] = lastFeedTime;
  char buf[320];
  size_t n = serializeJson(doc, buf);
  mqtt.publish(statusTopic.c_str(), (const uint8_t *)buf, n, false);
}

String nowText() {
  struct tm t;
  if (!getLocalTime(&t, 10)) return "";
  char buf[20];
  strftime(buf, sizeof(buf), "%Y-%m-%d %H:%M", &t);
  return String(buf);
}

// ======================= 执行机构 =======================
void setDoor(bool open) {
  doorOpen = open;
  doorServo.write(open ? DOOR_OPEN_ANGLE : DOOR_CLOSED_ANGLE);
  publishStatus();
}

void dispenseOnePortion() {
  feedServo.write(FEED_WORK_ANGLE);
  delay(FEED_WORK_MS);
  feedServo.write(FEED_REST_ANGLE);
  delay(FEED_BACK_MS);
}

void startFeed(int portions, const char *source) {
  if (feeding) return;
  if (portions < 1) portions = 1;
  if (portions > 5) portions = 5;
  feeding = true;
  publishStatus();

  for (int i = 0; i < portions; i++) {
    dispenseOnePortion();
  }

  // 出粮后重新称重
  if (scale.is_ready()) {
    float w = scale.get_units(5);
    if (w < 0) w = 0;
    foodWeight = w;
  }
  lastFeedTime = nowText();
  feeding = false;
  publishEvent(portions, source);
  publishStatus();
}

// ======================= MQTT 指令处理 =======================
void onMqttMessage(char *topic, byte *payload, unsigned int len) {
  JsonDocument doc;
  DeserializationError err = deserializeJson(doc, payload, len);
  if (err) return;

  const char *cmd = doc["cmd"] | "";
  if (strcmp(cmd, "feed") == 0) {
    startFeed(doc["portions"] | 1, "manual");
  } else if (strcmp(cmd, "door") == 0) {
    const char *action = doc["action"] | "close";
    setDoor(strcmp(action, "open") == 0);
  } else if (strcmp(cmd, "schedule") == 0) {
    scheduleCount = 0;
    JsonArray items = doc["items"].as<JsonArray>();
    for (JsonObject it : items) {
      if (scheduleCount >= MAX_SCHEDULES) break;
      const char *timeStr = it["time"] | "00:00";
      int h = 0, m = 0;
      sscanf(timeStr, "%d:%d", &h, &m);
      schedules[scheduleCount].hour = (uint8_t)h;
      schedules[scheduleCount].minute = (uint8_t)m;
      schedules[scheduleCount].portions = (uint8_t)(it["portions"] | 1);
      schedules[scheduleCount].enabled = it["enabled"] | true;
      scheduleCount++;
    }
    publishStatus();
  } else if (strcmp(cmd, "config") == 0) {
    waterMin = doc["waterMin"] | waterMin;
    weightMin = doc["weightMin"] | weightMin;
    gramsPerPortion = doc["gramsPerPortion"] | gramsPerPortion;
    publishStatus();
  } else if (strcmp(cmd, "sync") == 0) {
    publishStatus();
  }
}

// ======================= 传感器采集 =======================
void readSensors() {
  // 水位：模拟量线性映射到 0~100%
  int raw = analogRead(PIN_WATER);
  float pct = raw * 100.0f / WATER_ADC_MAX;
  waterLevel = constrain(pct, 0, 100);

  // 红外：低电平表示检测到宠物
  irDetected = (digitalRead(PIN_IR) == LOW);

  // 称重：每 500ms 读一次
  if (millis() - lastWeightRead > 500) {
    lastWeightRead = millis();
    if (scale.is_ready()) {
      float w = scale.get_units(2);
      if (w < 0) w = 0;
      if (w < 5000) foodWeight = w;  // 过滤异常值
    }
  }
}

// ======================= 定时任务 =======================
void checkSchedules() {
  struct tm t;
  if (!getLocalTime(&t, 10)) return;
  if (feeding) return;
  int minuteKey = t.tm_hour * 60 + t.tm_min;
  if (minuteKey == lastTriggerKey) return;  // 这一分钟已检查过
  lastTriggerKey = minuteKey;

  for (int i = 0; i < scheduleCount; i++) {
    if (!schedules[i].enabled) continue;
    if (schedules[i].hour == t.tm_hour && schedules[i].minute == t.tm_min) {
      startFeed(schedules[i].portions, "schedule");
      break;
    }
  }
}

// ======================= 报警指示 =======================
void updateAlarm() {
  bool low = (waterLevel < waterMin) || (foodWeight < weightMin);
  if (low && millis() - lastAlarm > 5000) {
    lastAlarm = millis();
    tone(PIN_BUZZER, 2000, 150);
  }
  // LED：联网常亮，报警时快闪
  if (low) {
    digitalWrite(PIN_LED, (millis() / 300) % 2);
  } else {
    digitalWrite(PIN_LED, WiFi.status() == WL_CONNECTED ? HIGH : LOW);
  }
}

// ======================= 连接管理 =======================
String chipIdHex() {
#if defined(ESP8266)
  return String(ESP.getChipId(), HEX);
#else
  uint64_t mac = ESP.getEfuseMac();
  return String((uint32_t)(mac & 0xFFFFFFFF), HEX);
#endif
}

void ensureWifi() {
  if (WiFi.status() == WL_CONNECTED) return;
  if (millis() - lastWifiTry < 5000) return;
  lastWifiTry = millis();
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
}

void ensureMqtt() {
  if (WiFi.status() != WL_CONNECTED || mqtt.connected()) return;
  if (millis() - lastReconnect < 3000) return;
  lastReconnect = millis();

  String clientId = String("feeder-") + DEVICE_ID + "-" + chipIdHex();
  if (mqtt.connect(clientId.c_str())) {
    mqtt.subscribe(cmdTopic.c_str());
    publishStatus();
  }
}

// ======================= setup / loop =======================
void setup() {
  Serial.begin(115200);
  pinMode(PIN_IR, INPUT_PULLUP);
  pinMode(PIN_BUZZER, OUTPUT);
  pinMode(PIN_LED, OUTPUT);

  doorServo.attach(PIN_DOOR);
  doorServo.write(DOOR_CLOSED_ANGLE);
  feedServo.attach(PIN_FEED);
  feedServo.write(FEED_REST_ANGLE);

  scale.begin(PIN_HX_DT, PIN_HX_SCK);
  scale.set_scale(SCALE_CALIBRATION);
  scale.tare();  // 上电去皮：此时食盆应为空或已知皮重

  statusTopic = String("petfeeder/") + DEVICE_ID + "/status";
  cmdTopic = String("petfeeder/") + DEVICE_ID + "/cmd";
  eventTopic = String("petfeeder/") + DEVICE_ID + "/event";

  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  configTime(8 * 3600, 0, "ntp.aliyun.com", "pool.ntp.org");  // 北京时间

  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setCallback(onMqttMessage);
  mqtt.setBufferSize(512);  // 定时计划 JSON 较长，扩大缓冲区
}

void loop() {
  ensureWifi();
  ensureMqtt();
  if (mqtt.connected()) mqtt.loop();

  readSensors();
  checkSchedules();
  updateAlarm();

  if (millis() - lastPublish > 1000) {
    lastPublish = millis();
    publishStatus();
  }
  delay(10);
}
