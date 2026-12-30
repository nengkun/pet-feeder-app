#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
电脑端「模拟喂食器」—— 没有硬件时用来联调 APP 的实机模式
零依赖：只用 Python 标准库（自带精简 MQTT 3.1.1 客户端），不需要 pip install 任何东西。

用法：
    python mock_feeder.py                          # 默认 broker.emqx.io:1883，设备号 feeder01
    python mock_feeder.py --host 192.168.1.10 --id feeder01

它会像真实下位机一样：
    - 每秒向 petfeeder/<id>/status 上报水位、余粮、红外、门状态
    - 订阅 petfeeder/<id>/cmd，响应 feed / door / schedule / config / sync
    - 出粮完成后向 petfeeder/<id>/event 发 {"type":"fed",...}

联调步骤：
    1. 先运行本脚本（保持窗口不关）
    2. 手机 APP → 设置 → 关闭「演示模式」→ 服务器/端口/设备编号保持一致 → 保存并连接
    3. 回到首页即可看到模拟设备的数据，点开门/立即喂食都能实时生效
"""
import argparse
import json
import random
import socket
import struct
import threading
import time
from datetime import datetime


# ------------------------------------------------------------------
# 精简 MQTT 3.1.1 客户端（只实现本项目用到的 CONNECT/SUBSCRIBE/PUBLISH）
# ------------------------------------------------------------------
class MiniMqtt:
    def __init__(self, host, port, client_id, on_message):
        self.host = host
        self.port = port
        self.client_id = client_id
        self.on_message = on_message
        self.sock = None
        self._buf = b""
        self._pid = 1
        self._lock = threading.Lock()
        self._connected = threading.Event()
        self._closed = False

    @staticmethod
    def _encode_len(n):
        out = bytearray()
        while True:
            b = n % 128
            n //= 128
            if n > 0:
                b |= 0x80
            out.append(b)
            if n == 0:
                break
        return bytes(out)

    @staticmethod
    def _str(s):
        b = s.encode("utf-8")
        return struct.pack("!H", len(b)) + b

    def _send(self, packet):
        with self._lock:
            self.sock.sendall(packet)

    def connect(self, keepalive=60):
        self.sock = socket.create_connection((self.host, self.port), timeout=10)
        self.sock.settimeout(None)
        var = self._str("MQTT") + bytes([4, 0x02]) + struct.pack("!H", keepalive)
        payload = self._str(self.client_id)
        body = var + payload
        self._send(bytes([0x10]) + self._encode_len(len(body)) + body)
        threading.Thread(target=self._reader, daemon=True).start()
        threading.Thread(target=self._pinger, args=(keepalive,), daemon=True).start()
        if not self._connected.wait(10):
            raise RuntimeError("MQTT 连接超时（CONNACK 未返回）")

    def _pinger(self, keepalive):
        while not self._closed:
            time.sleep(max(10, keepalive // 2))
            try:
                self._send(b"\xc0\x00")  # PINGREQ
            except Exception:
                return

    def subscribe(self, topic):
        self._pid += 1
        body = struct.pack("!H", self._pid) + self._str(topic) + bytes([0x01])
        self._send(bytes([0x82]) + self._encode_len(len(body)) + body)

    def publish(self, topic, payload, qos=0):
        if isinstance(payload, str):
            payload = payload.encode("utf-8")
        body = self._str(topic) + payload
        self._send(bytes([0x30 | (qos << 1)]) + self._encode_len(len(body)) + body)

    def disconnect(self):
        self._closed = True
        try:
            self._send(b"\xe0\x00")
        except Exception:
            pass
        try:
            self.sock.close()
        except Exception:
            pass

    # ---- 收包 ----
    def _recv_exact(self, n):
        while len(self._buf) < n:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise ConnectionError("连接已关闭")
            self._buf += chunk
        data, self._buf = self._buf[:n], self._buf[n:]
        return data

    def _recv_packet(self):
        h = self._recv_exact(1)[0]
        mult, length = 1, 0
        while True:
            b = self._recv_exact(1)[0]
            length += (b & 0x7F) * mult
            if not (b & 0x80):
                break
            mult *= 128
        body = self._recv_exact(length) if length else b""
        return h, body

    def _reader(self):
        try:
            while not self._closed:
                h, body = self._recv_packet()
                ptype = h >> 4
                if ptype == 2:  # CONNACK
                    self._connected.set()
                elif ptype == 3:  # PUBLISH
                    qos = (h >> 1) & 0x03
                    tlen = struct.unpack("!H", body[:2])[0]
                    topic = body[2:2 + tlen].decode("utf-8")
                    pos = 2 + tlen
                    if qos > 0:
                        pid = body[pos:pos + 2]
                        pos += 2
                        if qos == 1:
                            self._send(b"\x40\x02" + pid)  # PUBACK
                    payload = body[pos:]
                    try:
                        self.on_message(topic, payload.decode("utf-8"))
                    except Exception:
                        pass
        except Exception:
            self._connected.clear()


# ------------------------------------------------------------------
# 模拟喂食器
# ------------------------------------------------------------------
class MockFeeder:
    def __init__(self, host, port, device_id):
        self.host = host
        self.port = port
        self.device_id = device_id
        self.status_topic = f"petfeeder/{device_id}/status"
        self.cmd_topic = f"petfeeder/{device_id}/cmd"
        self.event_topic = f"petfeeder/{device_id}/event"

        # 设备状态
        self.water = 68.0          # 水位 %
        self.weight = 520.0        # 余粮 g
        self.ir = False            # 红外
        self.door_open = False
        self.feeding = False
        self.last_feed = ""

        # 阈值
        self.water_min = 20
        self.weight_min = 100
        self.grams_per_portion = 20

        self.schedules = []
        self._last_trigger_minute = None

        self.mqtt = MiniMqtt(host, port, f"mock-{device_id}", self._on_message)

    def connect(self):
        self.mqtt.connect()
        self.mqtt.subscribe(self.cmd_topic)
        print(f"[模拟设备] 已连接 {self.host}:{self.port}，设备号 {self.device_id}")
        print(f"[模拟设备] 已订阅 {self.cmd_topic}")

    # ---------------- 指令处理 ----------------
    def _on_message(self, topic, text):
        try:
            data = json.loads(text)
        except Exception as e:
            print(f"[模拟设备] 无法解析指令: {e}")
            return
        cmd = data.get("cmd")
        print(f"[模拟设备] 收到指令: {data}")
        if cmd == "feed":
            self.start_feed(int(data.get("portions", 1)), "manual")
        elif cmd == "door":
            self.door_open = data.get("action") == "open"
            print(f"[模拟设备] 食盒门 -> {'打开' if self.door_open else '关闭'}")
            self.publish_status()
        elif cmd == "schedule":
            self.schedules = data.get("items", [])
            print(f"[模拟设备] 收到定时计划 {len(self.schedules)} 条: {self.schedules}")
        elif cmd == "config":
            self.water_min = data.get("waterMin", self.water_min)
            self.weight_min = data.get("weightMin", self.weight_min)
            self.grams_per_portion = data.get("gramsPerPortion", self.grams_per_portion)
            print(f"[模拟设备] 阈值更新: 水位下限{self.water_min}% 余粮下限{self.weight_min}g 每份{self.grams_per_portion}g")
        elif cmd == "sync":
            self.publish_status()

    # ---------------- 动作 ----------------
    def start_feed(self, portions, source):
        if self.feeding:
            return
        self.feeding = True
        self.publish_status()
        threading.Thread(target=self._do_feed, args=(portions, source), daemon=True).start()

    def _do_feed(self, portions, source):
        time.sleep(2.0)  # 模拟出粮耗时
        self.weight = max(0.0, self.weight - portions * self.grams_per_portion)
        self.last_feed = datetime.now().strftime("%Y-%m-%d %H:%M")
        self.feeding = False
        event = {"type": "fed", "portions": portions, "source": source}
        self.mqtt.publish(self.event_topic, json.dumps(event), qos=1)
        print(f"[模拟设备] 出粮完成: {portions} 份 ({source})，余粮 {self.weight:.0f}g")
        self.publish_status()

    def publish_status(self):
        payload = {
            "online": True,
            "water": round(self.water),
            "weight": round(self.weight),
            "ir": self.ir,
            "door": "open" if self.door_open else "closed",
            "feeding": self.feeding,
            "rssi": -55 - random.randint(0, 10),
            "ip": "192.168.1.23",
            "lastFeed": self.last_feed,
        }
        try:
            self.mqtt.publish(self.status_topic, json.dumps(payload))
        except Exception:
            pass

    # ---------------- 主循环 ----------------
    def run(self):
        self.connect()
        try:
            while True:
                self.water = max(0.0, self.water - 0.02)
                if self.feeding:
                    self.ir = True
                elif random.random() < 0.06:
                    self.ir = not self.ir
                self._check_schedules()
                self.publish_status()
                time.sleep(1.0)
        except KeyboardInterrupt:
            print("\n[模拟设备] 已退出")
            self.mqtt.disconnect()

    def _check_schedules(self):
        now = datetime.now()
        key = now.strftime("%Y-%m-%d %H:%M")
        if key == self._last_trigger_minute:
            return
        self._last_trigger_minute = key
        if self.feeding:
            return
        for item in self.schedules:
            if not item.get("enabled", True):
                continue
            if item.get("time") == now.strftime("%H:%M"):
                self.start_feed(int(item.get("portions", 1)), "schedule")
                break


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="宠物喂食器模拟设备（零依赖）")
    parser.add_argument("--host", default="broker.emqx.io", help="MQTT 服务器")
    parser.add_argument("--port", type=int, default=1883, help="MQTT 端口")
    parser.add_argument("--id", default="feeder01", help="设备编号")
    args = parser.parse_args()
    MockFeeder(args.host, args.port, args.id).run()
