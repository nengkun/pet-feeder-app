import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_feeder_app/main.dart';
import 'package:pet_feeder_app/services/feeder_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('四个页面在手机尺寸下可正常渲染且无布局溢出', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final service = FeederService();
    await tester.pumpWidget(ChangeNotifierProvider.value(value: service, child: const PetFeederApp()));
    await tester.pump(const Duration(milliseconds: 300));

    // 首页
    expect(find.text('宠物喂食器'), findsOneWidget);
    expect(find.text('水位'), findsOneWidget);
    expect(find.text('余粮重量'), findsOneWidget);
    expect(find.text('红外检测'), findsOneWidget);
    expect(find.text('食盒门'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 定时
    await tester.tap(find.text('定时'));
    await tester.pumpAndSettle();
    expect(find.text('定时喂食'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 记录
    await tester.tap(find.text('记录'));
    await tester.pumpAndSettle();
    expect(find.text('喂食记录'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 设置
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(find.text('连接方式'), findsOneWidget);
    expect(find.text('报警阈值与出粮参数'), findsOneWidget);
    expect(tester.takeException(), isNull);

    service.dispose();
  });

  testWidgets('首页开关食盒门与立即喂食交互', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final service = FeederService();
    await tester.pumpWidget(ChangeNotifierProvider.value(value: service, child: const PetFeederApp()));
    await tester.pump(const Duration(milliseconds: 200));

    // 开门
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(service.state.doorOpen, isTrue);

    // 喂食
    await tester.tap(find.text('立即喂食').last);
    await tester.pump();
    expect(service.state.feeding, isTrue);
    await tester.pump(const Duration(seconds: 4));
    expect(service.history.isNotEmpty, isTrue);
    expect(service.history.first.source, '手动');

    service.dispose();
  });

  test('演示模式下水位缓慢下降、可新增定时计划', () {
    fakeAsync((async) {
      final service = FeederService();
      service.init();
      async.flushMicrotasks();
      final startWater = service.state.water;

      async.elapse(const Duration(seconds: 10));
      expect(service.state.water, lessThan(startWater));

      service.addSchedule(23, 59, 2);
      async.flushMicrotasks();
      expect(service.schedules.length, 4);

      service.dispose();
    });
  });
}
