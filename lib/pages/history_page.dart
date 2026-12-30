import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/feeder_service.dart';
import 'home_page.dart' show kTeal, kAmber, kInk, kSub;

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<FeederService>();
    final list = s.history;

    return Scaffold(
      appBar: AppBar(
        title: const Text('喂食记录'),
        actions: [
          if (list.isNotEmpty)
            IconButton(
              tooltip: '清空记录',
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('清空记录'),
                    content: const Text('确定要清空全部喂食记录吗？'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('清空')),
                    ],
                  ),
                );
                if (ok == true) await s.clearHistory();
              },
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
        ],
      ),
      body: list.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.receipt_long_outlined, size: 52, color: kSub.withValues(alpha: 0.45)),
                  const SizedBox(height: 12),
                  const Text('暂无喂食记录', style: TextStyle(color: kSub, fontSize: 14)),
                  const SizedBox(height: 4),
                  const Text('在首页点击「立即喂食」或等待定时任务触发', style: TextStyle(color: kSub, fontSize: 12)),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (ctx, i) {
                final r = list[i];
                final isAuto = r.source == '定时';
                final color = isAuto ? kAmber : kTeal;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Icon(
                            isAuto ? Icons.alarm_on : Icons.touch_app_outlined,
                            color: color,
                            size: 21,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.time, style: const TextStyle(color: kInk, fontSize: 14, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text(
                                '${r.source}喂食 · ${r.portions} 份',
                                style: const TextStyle(color: kSub, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${r.grams.toStringAsFixed(0)} g',
                            style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
