import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/feeder_service.dart';
import 'home_page.dart' show kTeal, kInk, kSub;

class SchedulePage extends StatelessWidget {
  const SchedulePage({super.key});

  Future<void> _pickAndAdd(BuildContext context, FeederService s) async {
    final now = TimeOfDay.now();
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: (now.hour + 1) % 24, minute: 0),
      helpText: '选择喂食时间',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !context.mounted) return;
    int portions = 1;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('设置喂食份数'),
          content: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: () => setState(() => portions = (portions - 1).clamp(1, 5)),
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('$portions 份', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              ),
              IconButton(
                onPressed: () => setState(() => portions = (portions + 1).clamp(1, 5)),
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确定')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await s.addSchedule(time.hour, time.minute, portions);
    if (!context.mounted) return;
    _toast(context, '已添加 ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')} 喂食计划');
  }

  Future<void> _edit(BuildContext context, FeederService s, FeedingSchedule item) async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: item.hour, minute: item.minute),
      helpText: '修改喂食时间',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !context.mounted) return;
    item.hour = time.hour;
    item.minute = time.minute;
    await s.updateSchedule(item);
    if (!context.mounted) return;
    _toast(context, '已更新为 ${item.timeText}');
  }

  void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<FeederService>();
    final enabledCount = s.schedules.where((e) => e.enabled).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('定时喂食'),
        actions: [
          IconButton(
            tooltip: '同步到设备',
            onPressed: () async {
              await s.syncSchedules();
              if (context.mounted) _toast(context, '已同步 ${s.schedules.length} 条计划到设备');
            },
            icon: const Icon(Icons.sync),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _pickAndAdd(context, s),
        backgroundColor: kTeal,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_alarm),
        label: const Text('添加定时'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: kTeal.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: kTeal, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '共 ${s.schedules.length} 条计划，已启用 $enabledCount 条。到点后设备自动出粮，计划会通过 MQTT 同步到下位机。',
                    style: const TextStyle(color: kInk, fontSize: 12.5, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (s.schedules.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: Column(
                children: [
                  Icon(Icons.alarm_off, size: 48, color: kSub.withValues(alpha: 0.5)),
                  const SizedBox(height: 12),
                  const Text('还没有定时计划', style: TextStyle(color: kSub, fontSize: 14)),
                  const SizedBox(height: 4),
                  const Text('点击右下角「添加定时」开始设置', style: TextStyle(color: kSub, fontSize: 12)),
                ],
              ),
            )
          else
            ...s.schedules.map((item) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => _edit(context, s, item),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: (item.enabled ? kTeal : kSub).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                Icons.alarm,
                                color: item.enabled ? kTeal : kSub,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.timeText,
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: item.enabled ? kInk : kSub,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${item.portions} 份 · 约 ${(item.portions * s.gramsPerPortion).toStringAsFixed(0)} g',
                                    style: const TextStyle(color: kSub, fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: item.enabled,
                              activeColor: kTeal,
                              onChanged: (v) async {
                                item.enabled = v;
                                await s.updateSchedule(item);
                              },
                            ),
                            IconButton(
                              onPressed: () async {
                                await s.removeSchedule(item.id);
                                if (context.mounted) _toast(context, '已删除 ${item.timeText} 计划');
                              },
                              icon: const Icon(Icons.delete_outline, color: kSub),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )),
        ],
      ),
    );
  }
}
