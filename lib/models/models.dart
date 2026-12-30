/// 数据模型：设备状态、喂食计划、喂食记录
library;

/// 设备实时状态（由下位机通过 MQTT 上报）
class DeviceState {
  bool online;
  double water; // 水位百分比 0~100
  double weight; // 余粮重量 g
  bool infrared; // 红外：宠物是否靠近/在进食
  bool doorOpen; // 食盒门是否打开
  bool feeding; // 是否正在出粮
  int rssi; // WiFi 信号强度 dBm
  String ip; // 设备 IP
  String lastFeedTime; // 最近一次喂食时间

  DeviceState({
    this.online = false,
    this.water = 0,
    this.weight = 0,
    this.infrared = false,
    this.doorOpen = false,
    this.feeding = false,
    this.rssi = -100,
    this.ip = '',
    this.lastFeedTime = '',
  });

  factory DeviceState.fromJson(Map<String, dynamic> j) {
    return DeviceState(
      online: j['online'] ?? true,
      water: (j['water'] as num?)?.toDouble() ?? 0,
      weight: (j['weight'] as num?)?.toDouble() ?? 0,
      infrared: j['ir'] == true,
      doorOpen: j['door'] == 'open' || j['door'] == true,
      feeding: j['feeding'] == true,
      rssi: (j['rssi'] as num?)?.toInt() ?? -100,
      ip: j['ip']?.toString() ?? '',
      lastFeedTime: j['lastFeed']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'online': online,
        'water': water,
        'weight': weight,
        'ir': infrared,
        'door': doorOpen ? 'open' : 'closed',
        'feeding': feeding,
        'rssi': rssi,
        'ip': ip,
        'lastFeed': lastFeedTime,
      };

  DeviceState copyWith({
    bool? online,
    double? water,
    double? weight,
    bool? infrared,
    bool? doorOpen,
    bool? feeding,
    int? rssi,
    String? ip,
    String? lastFeedTime,
  }) {
    return DeviceState(
      online: online ?? this.online,
      water: water ?? this.water,
      weight: weight ?? this.weight,
      infrared: infrared ?? this.infrared,
      doorOpen: doorOpen ?? this.doorOpen,
      feeding: feeding ?? this.feeding,
      rssi: rssi ?? this.rssi,
      ip: ip ?? this.ip,
      lastFeedTime: lastFeedTime ?? this.lastFeedTime,
    );
  }
}

/// 定时喂食计划
class FeedingSchedule {
  final String id;
  int hour;
  int minute;
  int portions; // 份数
  bool enabled;

  FeedingSchedule({
    required this.id,
    required this.hour,
    required this.minute,
    this.portions = 1,
    this.enabled = true,
  });

  String get timeText =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  factory FeedingSchedule.fromJson(Map<String, dynamic> j) => FeedingSchedule(
        id: j['id']?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString(),
        hour: (j['hour'] as num?)?.toInt() ?? 8,
        minute: (j['minute'] as num?)?.toInt() ?? 0,
        portions: (j['portions'] as num?)?.toInt() ?? 1,
        enabled: j['enabled'] != false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'hour': hour,
        'minute': minute,
        'portions': portions,
        'enabled': enabled,
      };

  /// 下发给设备的精简格式
  Map<String, dynamic> toDeviceJson() => {
        'time': timeText,
        'portions': portions,
        'enabled': enabled,
      };
}

/// 喂食记录
class FeedRecord {
  final String time;
  final int portions;
  final double grams;
  final String source; // 手动 / 定时 / 设备

  FeedRecord({
    required this.time,
    required this.portions,
    required this.grams,
    required this.source,
  });

  factory FeedRecord.fromJson(Map<String, dynamic> j) => FeedRecord(
        time: j['time']?.toString() ?? '',
        portions: (j['portions'] as num?)?.toInt() ?? 0,
        grams: (j['grams'] as num?)?.toDouble() ?? 0,
        source: j['source']?.toString() ?? '手动',
      );

  Map<String, dynamic> toJson() => {
        'time': time,
        'portions': portions,
        'grams': grams,
        'source': source,
      };
}
