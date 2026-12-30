/// 核心服务：MQTT 通信 + 演示模式模拟 + 本地持久化
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

class FeederService extends ChangeNotifier {
  // ---------------- 连接配置 ----------------
  String brokerHost = 'broker.emqx.io';
  int brokerPort = 1883;
  String deviceId = 'feeder01';
  String username = '';
  String password = '';
  bool demoMode = true;

  // ---------------- 阈值配置 ----------------
  double waterMin = 20; // 水位下限 %
  double weightMin = 100; // 余粮下限 g
  double gramsPerPortion = 20; // 每份克数
  double tankCapacity = 1000; // 粮仓容量 g

  // ---------------- 运行状态 ----------------
  bool mqttConnected = false;
  bool connecting = false;
  String? lastError;
  DeviceState state = DeviceState();
  List<FeedingSchedule> schedules = [];
  List<FeedRecord> history = [];

  MqttServerClient? _client;
  StreamSubscription? _msgSub;
  Timer? _demoTimer;
  final Random _rand = Random();
  bool _demoFeeding = false;
  int _demoFeedTicks = 0;
  String? _lastAutoFeedKey;

  // ---------------- 主题 ----------------
  String get statusTopic => 'petfeeder/$deviceId/status';
  String get eventTopic => 'petfeeder/$deviceId/event';
  String get cmdTopic => 'petfeeder/$deviceId/cmd';

  // ---------------- 派生状态 ----------------
  bool get isOnline => demoMode ? true : (mqttConnected && state.online);
  bool get waterLow => state.water < waterMin;
  bool get weightLow => state.weight < weightMin;
  double get weightPercent =>
      tankCapacity <= 0 ? 0 : (state.weight / tankCapacity).clamp(0, 1).toDouble();

  List<FeedRecord> get todayRecords {
    final today = _dateKey(DateTime.now());
    return history.where((r) => r.time.startsWith(today)).toList();
  }

  int get todayPortions =>
      todayRecords.fold(0, (sum, r) => sum + r.portions);

  // ---------------- 初始化 ----------------
  Future<void> init() async {
    await _loadPrefs();
    if (demoMode) {
      _startDemo();
    } else {
      connect();
    }
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    brokerHost = p.getString('brokerHost') ?? brokerHost;
    brokerPort = p.getInt('brokerPort') ?? brokerPort;
    deviceId = p.getString('deviceId') ?? deviceId;
    username = p.getString('username') ?? username;
    password = p.getString('password') ?? password;
    demoMode = p.getBool('demoMode') ?? demoMode;
    waterMin = p.getDouble('waterMin') ?? waterMin;
    weightMin = p.getDouble('weightMin') ?? weightMin;
    gramsPerPortion = p.getDouble('gramsPerPortion') ?? gramsPerPortion;
    tankCapacity = p.getDouble('tankCapacity') ?? tankCapacity;

    final s = p.getString('schedules');
    if (s != null && s.isNotEmpty) {
      schedules = (jsonDecode(s) as List)
          .map((e) => FeedingSchedule.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      schedules = [
        FeedingSchedule(id: '1', hour: 8, minute: 0, portions: 1),
        FeedingSchedule(id: '2', hour: 12, minute: 0, portions: 1),
        FeedingSchedule(id: '3', hour: 18, minute: 0, portions: 1),
      ];
    }
    final h = p.getString('history');
    if (h != null && h.isNotEmpty) {
      history = (jsonDecode(h) as List)
          .map((e) => FeedRecord.fromJson(e as Map<String, dynamic>))
          .toList();
    }
  }

  Future<void> _saveConfig() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('brokerHost', brokerHost);
    await p.setInt('brokerPort', brokerPort);
    await p.setString('deviceId', deviceId);
    await p.setString('username', username);
    await p.setString('password', password);
    await p.setBool('demoMode', demoMode);
    await p.setDouble('waterMin', waterMin);
    await p.setDouble('weightMin', weightMin);
    await p.setDouble('gramsPerPortion', gramsPerPortion);
    await p.setDouble('tankCapacity', tankCapacity);
  }

  Future<void> _saveSchedules() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('schedules', jsonEncode(schedules.map((e) => e.toJson()).toList()));
  }

  Future<void> _saveHistory() async {
    final p = await SharedPreferences.getInstance();
    if (history.length > 100) history = history.sublist(0, 100);
    await p.setString('history', jsonEncode(history.map((e) => e.toJson()).toList()));
  }

  // ---------------- 配置更新 ----------------
  Future<void> updateConfig({
    String? host,
    int? port,
    String? id,
    String? user,
    String? pass,
    bool? demo,
    double? wMin,
    double? wtMin,
    double? gPerPortion,
    double? capacity,
  }) async {
    final hostChanged = host != null && host != brokerHost;
    final portChanged = port != null && port != brokerPort;
    final idChanged = id != null && id != deviceId;
    final demoChanged = demo != null && demo != demoMode;

    if (host != null) brokerHost = host.trim();
    if (port != null) brokerPort = port;
    if (id != null) deviceId = id.trim();
    if (user != null) username = user.trim();
    if (pass != null) password = pass;
    if (demo != null) demoMode = demo;
    if (wMin != null) waterMin = wMin;
    if (wtMin != null) weightMin = wtMin;
    if (gPerPortion != null) gramsPerPortion = gPerPortion;
    if (capacity != null) tankCapacity = capacity;

    await _saveConfig();
    notifyListeners();

    if (demoChanged || (demoMode && (hostChanged || portChanged || idChanged))) {
      if (demoMode) {
        await disconnect();
        _startDemo();
      } else {
        _stopDemo();
        await connect();
      }
    } else if (!demoMode && (hostChanged || portChanged || idChanged)) {
      await connect();
    }
  }

  // ---------------- MQTT ----------------
  Future<void> connect() async {
    if (demoMode) return;
    if (kIsWeb) {
      connecting = false;
      mqttConnected = false;
      lastError = '网页版仅支持演示模式，实机模式请使用安装版 APP';
      notifyListeners();
      return;
    }
    await disconnect();
    connecting = true;
    lastError = null;
    notifyListeners();

    final clientId = 'flutter_${DateTime.now().millisecondsSinceEpoch}';
    final client = MqttServerClient.withPort(brokerHost, clientId, brokerPort);
    client.keepAlivePeriod = 30;
    client.connectTimeoutPeriod = 8000;
    client.autoReconnect = true;
    client.logging(on: false);
    client.onConnected = () {
      mqttConnected = true;
      connecting = false;
      lastError = null;
      client.subscribe(statusTopic, MqttQos.atLeastOnce);
      client.subscribe(eventTopic, MqttQos.atLeastOnce);
      _publish({'cmd': 'sync'});
      notifyListeners();
    };
    client.onDisconnected = () {
      mqttConnected = false;
      state = state.copyWith(online: false);
      notifyListeners();
    };
    _client = client;

    try {
      await client.connect(username.isEmpty ? null : username,
          password.isEmpty ? null : password);
      _msgSub?.cancel();
      _msgSub = client.updates?.listen(_onMessage);
    } catch (e) {
      connecting = false;
      mqttConnected = false;
      lastError = '连接失败：$e';
      client.disconnect();
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    await _msgSub?.cancel();
    _msgSub = null;
    try {
      _client?.disconnect();
    } catch (_) {}
    _client = null;
    mqttConnected = false;
    state = state.copyWith(online: false);
    notifyListeners();
  }

  void _onMessage(List<MqttReceivedMessage<MqttMessage>> events) {
    for (final e in events) {
      final msg = e.payload as MqttPublishMessage;
      final text = MqttPublishPayload.bytesToStringAsString(msg.payload.message);
      try {
        final json = jsonDecode(text) as Map<String, dynamic>;
        if (e.topic == statusTopic) {
          state = DeviceState.fromJson(json);
          notifyListeners();
        } else if (e.topic == eventTopic) {
          if (json['type'] == 'fed') {
            _addRecord(
              portions: (json['portions'] as num?)?.toInt() ?? 1,
              source: json['source']?.toString() == 'schedule' ? '定时' : '手动',
            );
          }
        }
      } catch (_) {}
    }
  }

  void _publish(Map<String, dynamic> payload) {
    if (_client == null || !mqttConnected) return;
    final builder = MqttClientPayloadBuilder()..addString(jsonEncode(payload));
    _client!.publishMessage(cmdTopic, MqttQos.atLeastOnce, builder.payload!);
  }

  // ---------------- 演示模式 ----------------
  void _startDemo() {
    _demoTimer?.cancel();
    state = DeviceState(
      online: true,
      water: 68,
      weight: 520,
      infrared: false,
      doorOpen: false,
      feeding: false,
      rssi: -56,
      ip: '192.168.1.23',
      lastFeedTime: '',
    );
    notifyListeners();
    _demoTimer = Timer.periodic(const Duration(seconds: 1), _demoTick);
  }

  void _stopDemo() {
    _demoTimer?.cancel();
    _demoTimer = null;
    _demoFeeding = false;
    notifyListeners();
  }

  void _demoTick(Timer t) {
    // 水位缓慢下降
    double water = state.water;
    if (water > 0) water = (water - 0.02).clamp(0, 100).toDouble();
    // 余粮缓慢蒸发一点，模拟自然消耗
    double weight = state.weight;

    bool ir = state.infrared;
    if (_demoFeeding) {
      _demoFeedTicks--;
      ir = true;
      if (_demoFeedTicks <= 0) {
        _demoFeeding = false;
        ir = false;
      }
    } else {
      // 随机出现宠物靠近
      if (_rand.nextDouble() < 0.04) ir = !ir;
    }

    // 定时喂食触发
    if (!_demoFeeding) {
      final now = DateTime.now();
      for (final s in schedules) {
        if (!s.enabled) continue;
        if (s.hour == now.hour && s.minute == now.minute) {
          final key = '${now.year}-${now.month}-${now.day}-${s.id}-${now.hour}-${now.minute}';
          if (_lastAutoFeedKey != key) {
            _lastAutoFeedKey = key;
            _demoStartFeed(s.portions, '定时');
            break;
          }
        }
      }
    }

    state = state.copyWith(
      online: true,
      water: water,
      weight: weight,
      infrared: ir,
      feeding: _demoFeeding,
      rssi: -50 - _rand.nextInt(12),
      ip: state.ip.isEmpty ? '192.168.1.23' : state.ip,
    );
    notifyListeners();
  }

  void _demoStartFeed(int portions, String source) {
    _demoFeeding = true;
    _demoFeedTicks = 3;
    state = state.copyWith(feeding: true);
    Timer(const Duration(seconds: 3), () {
      final newWeight = (state.weight - portions * gramsPerPortion).clamp(0, tankCapacity).toDouble();
      state = state.copyWith(
        weight: newWeight,
        feeding: false,
        lastFeedTime: _fmtNow(),
      );
      _addRecord(portions: portions, source: source);
    });
    notifyListeners();
  }

  // ---------------- 控制指令 ----------------
  /// 立即喂食
  Future<void> feed(int portions) async {
    if (demoMode) {
      if (_demoFeeding) return;
      _demoStartFeed(portions, '手动');
      return;
    }
    _publish({'cmd': 'feed', 'portions': portions});
    _addRecord(portions: portions, source: '手动');
  }

  /// 开关食盒门
  Future<void> setDoor(bool open) async {
    if (demoMode) {
      state = state.copyWith(doorOpen: open);
      notifyListeners();
      return;
    }
    _publish({'cmd': 'door', 'action': open ? 'open' : 'close'});
  }

  /// 同步定时计划到设备
  Future<void> syncSchedules() async {
    await _saveSchedules();
    if (demoMode) {
      notifyListeners();
      return;
    }
    _publish({
      'cmd': 'schedule',
      'items': schedules.map((e) => e.toDeviceJson()).toList(),
    });
  }

  /// 同步阈值配置到设备
  Future<void> syncConfig() async {
    await _saveConfig();
    if (demoMode) {
      notifyListeners();
      return;
    }
    _publish({
      'cmd': 'config',
      'waterMin': waterMin,
      'weightMin': weightMin,
      'gramsPerPortion': gramsPerPortion,
    });
  }

  // ---------------- 计划管理 ----------------
  Future<void> addSchedule(int hour, int minute, int portions) async {
    schedules.add(FeedingSchedule(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      hour: hour,
      minute: minute,
      portions: portions,
    ));
    schedules.sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
    await syncSchedules();
  }

  Future<void> updateSchedule(FeedingSchedule s) async {
    final i = schedules.indexWhere((e) => e.id == s.id);
    if (i >= 0) schedules[i] = s;
    schedules.sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
    await syncSchedules();
  }

  Future<void> removeSchedule(String id) async {
    schedules.removeWhere((e) => e.id == id);
    await syncSchedules();
  }

  // ---------------- 记录 ----------------
  void _addRecord({required int portions, required String source}) {
    history.insert(
      0,
      FeedRecord(
        time: _fmtNow(),
        portions: portions,
        grams: portions * gramsPerPortion,
        source: source,
      ),
    );
    _saveHistory();
    notifyListeners();
  }

  Future<void> clearHistory() async {
    history.clear();
    await _saveHistory();
    notifyListeners();
  }

  String _fmtNow() {
    final n = DateTime.now();
    return '${_dateKey(n)} ${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}';
  }

  static String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _demoTimer?.cancel();
    _msgSub?.cancel();
    try {
      _client?.disconnect();
    } catch (_) {}
    super.dispose();
  }
}
