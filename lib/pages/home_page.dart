import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/feeder_service.dart';

const kTeal = Color(0xFF2F8F7B);
const kAmber = Color(0xFFE9963E);
const kRed = Color(0xFFD9534F);
const kInk = Color(0xFF17212B);
const kSub = Color(0xFF7B8794);

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _portions = 1;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<FeederService>();
    final d = s.state;

    return Scaffold(
      appBar: AppBar(
        title: const Text('宠物喂食器'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: _OnlineBadge(online: s.isOnline, demo: s.demoMode),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => s.demoMode ? null : s.connect(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            _DeviceBanner(service: s),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _GaugeCard(
                    title: '水位',
                    icon: Icons.water_drop_outlined,
                    color: const Color(0xFF3B82C4),
                    value: '${d.water.toStringAsFixed(0)}%',
                    hint: s.waterLow ? '水位偏低，请加水' : '水位正常',
                    warning: s.waterLow,
                    progress: (d.water / 100).clamp(0, 1).toDouble(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _GaugeCard(
                    title: '余粮重量',
                    icon: Icons.scale_outlined,
                    color: kTeal,
                    value: '${d.weight.toStringAsFixed(0)} g',
                    hint: s.weightLow ? '余粮不足，请加粮' : '余粮充足',
                    warning: s.weightLow,
                    progress: s.weightPercent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _IrCard(active: d.infrared && d.feeding, detected: d.infrared),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _DoorCard(
                    open: d.doorOpen,
                    onChanged: (v) => s.setDoor(v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _FeedCard(
              portions: _portions,
              feeding: d.feeding,
              enabled: s.isOnline,
              onMinus: () => setState(() => _portions = (_portions - 1).clamp(1, 5)),
              onPlus: () => setState(() => _portions = (_portions + 1).clamp(1, 5)),
              onFeed: () async {
                await s.feed(_portions);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('已下发喂食指令：$_portions 份（约 ${(_portions * s.gramsPerPortion).toStringAsFixed(0)} g）'),
                    behavior: SnackBarBehavior.floating,
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
            ),
            const SizedBox(height: 14),
            _TodayCard(
              count: s.todayRecords.length,
              portions: s.todayPortions,
              grams: s.todayRecords.fold<double>(0, (a, b) => a + b.grams),
              lastFeed: d.lastFeedTime.isEmpty ? '暂无' : d.lastFeedTime,
            ),
            const SizedBox(height: 14),
            _RecentRecords(service: s),
          ],
        ),
      ),
    );
  }
}

class _OnlineBadge extends StatelessWidget {
  final bool online;
  final bool demo;
  const _OnlineBadge({required this.online, required this.demo});

  @override
  Widget build(BuildContext context) {
    final color = online ? kTeal : kRed;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            online ? (demo ? '演示模式' : '在线') : '离线',
            style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _DeviceBanner extends StatelessWidget {
  final FeederService service;
  const _DeviceBanner({required this.service});

  @override
  Widget build(BuildContext context) {
    final d = service.state;
    final online = service.isOnline;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF2F8F7B), Color(0xFF48A894)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.pets, color: Colors.white, size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '设备 ${service.deviceId}',
                  style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  online
                      ? (service.demoMode
                          ? '本地模拟运行中 · 未连接真实硬件'
                          : 'WiFi ${d.ip.isEmpty ? "--" : d.ip} · 信号 ${d.rssi} dBm')
                      : (service.connecting ? '正在连接 MQTT 服务器…' : '设备离线，请检查连接'),
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12.5),
                ),
              ],
            ),
          ),
          Icon(
            online ? Icons.wifi_tethering : Icons.wifi_tethering_off,
            color: Colors.white.withValues(alpha: 0.9),
          ),
        ],
      ),
    );
  }
}

class _GaugeCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final String value;
  final String hint;
  final bool warning;
  final double progress;

  const _GaugeCard({
    required this.title,
    required this.icon,
    required this.color,
    required this.value,
    required this.hint,
    required this.warning,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final c = warning ? kRed : color;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: c),
                const SizedBox(width: 6),
                Text(title, style: const TextStyle(color: kSub, fontSize: 13)),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              value,
              style: const TextStyle(color: kInk, fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 7,
                backgroundColor: c.withValues(alpha: 0.12),
                valueColor: AlwaysStoppedAnimation(c),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              hint,
              style: TextStyle(color: warning ? kRed : kSub, fontSize: 11.5),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _IrCard extends StatelessWidget {
  final bool active;
  final bool detected;
  const _IrCard({required this.active, required this.detected});

  @override
  Widget build(BuildContext context) {
    final c = active ? kAmber : (detected ? kTeal : kSub);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.sensors, size: 18, color: kSub),
                SizedBox(width: 6),
                Text('红外检测', style: TextStyle(color: kSub, fontSize: 13)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    detected ? Icons.pets : Icons.pets_outlined,
                    color: c,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    active ? '正在进食' : (detected ? '宠物靠近' : '未检测到'),
                    style: TextStyle(color: c, fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              detected ? '红外传感器已触发' : '食盆附近无宠物',
              style: const TextStyle(color: kSub, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _DoorCard extends StatelessWidget {
  final bool open;
  final ValueChanged<bool> onChanged;
  const _DoorCard({required this.open, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final c = open ? kAmber : kTeal;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.door_sliding_outlined, size: 18, color: kSub),
                SizedBox(width: 6),
                Text('食盒门', style: TextStyle(color: kSub, fontSize: 13)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    open ? Icons.lock_open : Icons.lock_outline,
                    color: c,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    open ? '已打开' : '已关闭',
                    style: TextStyle(color: c, fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                Switch(
                  value: open,
                  onChanged: onChanged,
                  activeColor: kAmber,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              open ? '点击开关可关闭食盒门' : '点击开关可远程开门',
              style: const TextStyle(color: kSub, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedCard extends StatelessWidget {
  final int portions;
  final bool feeding;
  final bool enabled;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onFeed;

  const _FeedCard({
    required this.portions,
    required this.feeding,
    required this.enabled,
    required this.onMinus,
    required this.onPlus,
    required this.onFeed,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.restaurant, color: kTeal, size: 18),
                const SizedBox(width: 6),
                const Text('立即喂食', style: TextStyle(color: kInk, fontSize: 15, fontWeight: FontWeight.w700)),
                const Spacer(),
                if (feeding)
                  const Row(
                    children: [
                      SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: kAmber)),
                      SizedBox(width: 6),
                      Text('出粮中…', style: TextStyle(color: kAmber, fontSize: 12.5)),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Text('喂食份数', style: TextStyle(color: kSub, fontSize: 13)),
                const Spacer(),
                _RoundBtn(icon: Icons.remove, onTap: onMinus),
                SizedBox(
                  width: 52,
                  child: Text(
                    '$portions',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: kInk, fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                ),
                _RoundBtn(icon: Icons.add, onTap: onPlus),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: (enabled && !feeding) ? onFeed : null,
                style: FilledButton.styleFrom(
                  backgroundColor: kTeal,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.pets),
                label: Text(
                  feeding ? '正在出粮…' : (enabled ? '立即喂食' : '设备离线'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _RoundBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: const Color(0xFFF0F3F5),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 18, color: kInk),
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  final int count;
  final int portions;
  final double grams;
  final String lastFeed;

  const _TodayCard({
    required this.count,
    required this.portions,
    required this.grams,
    required this.lastFeed,
  });

  @override
  Widget build(BuildContext context) {
    Widget item(String label, String value) => Expanded(
          child: Column(
            children: [
              Text(value, style: const TextStyle(color: kInk, fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(label, style: const TextStyle(color: kSub, fontSize: 11.5)),
            ],
          ),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.today_outlined, size: 18, color: kTeal),
                const SizedBox(width: 6),
                const Text('今日喂食统计', style: TextStyle(color: kInk, fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '最近：$lastFeed',
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: kSub, fontSize: 11.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                item('喂食次数', '$count'),
                item('总份数', '$portions'),
                item('总重量', '${grams.toStringAsFixed(0)} g'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentRecords extends StatelessWidget {
  final FeederService service;
  const _RecentRecords({required this.service});

  @override
  Widget build(BuildContext context) {
    final list = service.history.take(3).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.history, size: 18, color: kTeal),
                SizedBox(width: 6),
                Text('最近喂食记录', style: TextStyle(color: kInk, fontSize: 15, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 8),
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: Text('暂无喂食记录', style: TextStyle(color: kSub, fontSize: 13)),
                ),
              )
            else
              ...list.map((r) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: kTeal.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.pets, size: 16, color: kTeal),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.time, style: const TextStyle(color: kInk, fontSize: 13.5, fontWeight: FontWeight.w600)),
                              Text('${r.source}喂食 · ${r.portions} 份', style: const TextStyle(color: kSub, fontSize: 11.5)),
                            ],
                          ),
                        ),
                        Text('${r.grams.toStringAsFixed(0)} g', style: const TextStyle(color: kTeal, fontSize: 13, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  )),
          ],
        ),
      ),
    );
  }
}
