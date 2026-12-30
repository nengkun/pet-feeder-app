// 实机模式端到端联调测试（需要联网，连接公共 MQTT 服务器）
// 运行方式：
//   flutter test test_live/mqtt_live_test.dart
// 测试会自动启动 tools/mock_feeder.py 模拟下位机，验证 APP 与「设备」的 MQTT 双向通信。
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pet_feeder_app/services/feeder_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<bool> waitFor(bool Function() cond, {int seconds = 20}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    if (cond()) return true;
    await Future.delayed(const Duration(milliseconds: 200));
  }
  return false;
}

void main() {
  test('APP 实机模式与模拟下位机通过 MQTT 双向通信', () async {
    final deviceId = 'feeder_test_${DateTime.now().millisecondsSinceEpoch % 100000}';
    // 如本机 python 未装 paho-mqtt，可用环境变量 MOCK_PYTHON 指定解释器路径
    final python = Platform.environment['MOCK_PYTHON'] ?? (Platform.isWindows ? 'python' : 'python3');
    final proc = await Process.start(
      python,
      ['tools/mock_feeder.py', '--host', 'broker.emqx.io', '--id', deviceId],
      workingDirectory: Directory.current.path,
    );
    proc.stdout.transform(const SystemEncoding().decoder).listen((s) => stdout.write('  [sim] $s'));
    proc.stderr.transform(const SystemEncoding().decoder).listen((s) => stderr.write('  [sim] $s'));

    SharedPreferences.setMockInitialValues({
      'brokerHost': 'broker.emqx.io',
      'brokerPort': 1883,
      'deviceId': deviceId,
      'demoMode': false,
      'waterMin': 20.0,
      'weightMin': 100.0,
      'gramsPerPortion': 20.0,
      'tankCapacity': 1000.0,
    });

    final service = FeederService();
    await service.init();

    // 1. 能收到设备状态上报
    expect(await waitFor(() => service.mqttConnected), isTrue, reason: 'MQTT 未连接成功');
    expect(await waitFor(() => service.state.online && service.state.water > 0), isTrue,
        reason: '未收到设备状态上报');
    expect(service.state.weight, greaterThan(0));
    expect(service.isOnline, isTrue);
    final weightBefore = service.state.weight;

    // 2. 远程开门指令 -> 设备状态 door=open
    await service.setDoor(true);
    expect(await waitFor(() => service.state.doorOpen), isTrue, reason: '开门指令未生效');

    // 3. 立即喂食 -> 设备执行后回报 fed 事件，APP 记录并扣减余粮
    await service.feed(2);
    expect(await waitFor(() => service.history.isNotEmpty), isTrue, reason: '未收到喂食完成事件');
    expect(service.history.first.portions, 2);
    expect(service.history.first.source, '手动');
    expect(await waitFor(() => service.state.weight < weightBefore), isTrue, reason: '余粮未扣减');

    // 4. 下发定时计划 / 阈值（设备端接收，无异常即可）
    await service.addSchedule(8, 30, 1);
    await service.syncConfig();
    await Future.delayed(const Duration(seconds: 2));

    await service.disconnect();
    service.dispose();
    proc.kill();
    await Future.delayed(const Duration(milliseconds: 500));
  }, timeout: const Timeout(Duration(seconds: 90)));
}
