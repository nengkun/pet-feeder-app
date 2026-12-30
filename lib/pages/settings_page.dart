import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/feeder_service.dart';
import 'home_page.dart' show kTeal, kRed, kInk, kSub;

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _deviceId;
  late final TextEditingController _user;
  late final TextEditingController _pass;
  late final TextEditingController _waterMin;
  late final TextEditingController _weightMin;
  late final TextEditingController _grams;
  late final TextEditingController _capacity;
  bool _inited = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_inited) return;
    final s = context.read<FeederService>();
    _host = TextEditingController(text: s.brokerHost);
    _port = TextEditingController(text: '${s.brokerPort}');
    _deviceId = TextEditingController(text: s.deviceId);
    _user = TextEditingController(text: s.username);
    _pass = TextEditingController(text: s.password);
    _waterMin = TextEditingController(text: s.waterMin.toStringAsFixed(0));
    _weightMin = TextEditingController(text: s.weightMin.toStringAsFixed(0));
    _grams = TextEditingController(text: s.gramsPerPortion.toStringAsFixed(0));
    _capacity = TextEditingController(text: s.tankCapacity.toStringAsFixed(0));
    _inited = true;
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _deviceId.dispose();
    _user.dispose();
    _pass.dispose();
    _waterMin.dispose();
    _weightMin.dispose();
    _grams.dispose();
    _capacity.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _saveConnection() async {
    final s = context.read<FeederService>();
    await s.updateConfig(
      host: _host.text,
      port: int.tryParse(_port.text) ?? 1883,
      id: _deviceId.text,
      user: _user.text,
      pass: _pass.text,
    );
    if (!mounted) return;
    _toast(s.demoMode ? '已保存（演示模式）' : '已保存并重新连接');
  }

  Future<void> _saveThresholds() async {
    final s = context.read<FeederService>();
    await s.updateConfig(
      wMin: double.tryParse(_waterMin.text) ?? s.waterMin,
      wtMin: double.tryParse(_weightMin.text) ?? s.weightMin,
      gPerPortion: double.tryParse(_grams.text) ?? s.gramsPerPortion,
      capacity: double.tryParse(_capacity.text) ?? s.tankCapacity,
    );
    await s.syncConfig();
    if (!mounted) return;
    _toast('阈值已保存并同步到设备');
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<FeederService>();

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          _SectionTitle(title: '连接方式', icon: Icons.wifi),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('演示模式（无需硬件）', style: TextStyle(color: kInk, fontSize: 14, fontWeight: FontWeight.w600)),
                            SizedBox(height: 2),
                            Text(
                              kIsWeb
                                  ? '网页版仅支持演示模式；实机 MQTT 请使用安装版 APP'
                                  : '本地模拟水位、重量、红外和开门动作，用于演示和调试界面',
                              style: TextStyle(color: kSub, fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: s.demoMode,
                        activeColor: kTeal,
                        onChanged: kIsWeb
                            ? null
                            : (v) async {
                                await s.updateConfig(demo: v);
                                if (mounted) _toast(v ? '已切换到演示模式' : '已切换到 MQTT 实机模式');
                              },
                      ),
                    ],
                  ),
                  const Divider(height: 26),
                  _Field(label: 'MQTT 服务器', controller: _host, hint: 'broker.emqx.io'),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: _Field(label: '端口', controller: _port, hint: '1883', number: true)),
                      const SizedBox(width: 10),
                      Expanded(flex: 2, child: _Field(label: '设备编号', controller: _deviceId, hint: 'feeder01')),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: _Field(label: '用户名（可选）', controller: _user, hint: '留空')), 
                      const SizedBox(width: 10),
                      Expanded(child: _Field(label: '密码（可选）', controller: _pass, hint: '留空', obscure: true)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: OutlinedButton.icon(
                            onPressed: s.demoMode ? null : _saveConnection,
                            icon: const Icon(Icons.link),
                            label: const Text('保存并连接'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: OutlinedButton.icon(
                            onPressed: s.demoMode
                                ? null
                                : () async {
                                    await s.disconnect();
                                    if (mounted) _toast('已断开连接');
                                  },
                            icon: const Icon(Icons.link_off),
                            label: const Text('断开'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!s.demoMode) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(
                          s.mqttConnected ? Icons.check_circle : Icons.error_outline,
                          size: 15,
                          color: s.mqttConnected ? kTeal : kRed,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            s.connecting
                                ? '正在连接 ${s.brokerHost}:${s.brokerPort} …'
                                : (s.lastError ?? (s.mqttConnected ? '已连接 ${s.brokerHost}:${s.brokerPort}' : '未连接')),
                            style: TextStyle(color: s.mqttConnected ? kTeal : kRed, fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _SectionTitle(title: '报警阈值与出粮参数', icon: Icons.tune),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: _Field(label: '水位下限 %', controller: _waterMin, number: true)),
                      const SizedBox(width: 10),
                      Expanded(child: _Field(label: '余粮下限 g', controller: _weightMin, number: true)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: _Field(label: '每份克数 g', controller: _grams, number: true)),
                      const SizedBox(width: 10),
                      Expanded(child: _Field(label: '粮仓容量 g', controller: _capacity, number: true)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: FilledButton.icon(
                      onPressed: _saveThresholds,
                      style: FilledButton.styleFrom(backgroundColor: kTeal),
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('保存并同步到设备'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _SectionTitle(title: '通信协议（对接下位机用）', icon: Icons.cable),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TopicRow('设备状态上报', s.statusTopic, '设备 → APP', kTeal),
                  const SizedBox(height: 10),
                  _TopicRow('控制指令下发', s.cmdTopic, 'APP → 设备', const Color(0xFF3B82C4)),
                  const SizedBox(height: 10),
                  _TopicRow('喂食事件上报', s.eventTopic, '设备 → APP', kTeal),
                  const SizedBox(height: 14),
                  const Text('状态 JSON 示例', style: TextStyle(color: kInk, fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  _CodeBlock('{\n  "online": true,\n  "water": 68,\n  "weight": 520,\n  "ir": false,\n  "door": "closed",\n  "feeding": false,\n  "rssi": -56,\n  "ip": "192.168.1.23",\n  "lastFeed": "2026-12-30 08:00"\n}'),
                  const SizedBox(height: 12),
                  const Text('指令 JSON 示例', style: TextStyle(color: kInk, fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  _CodeBlock('{"cmd":"feed","portions":1}\n{"cmd":"door","action":"open"}\n{"cmd":"schedule","items":[{"time":"08:00","portions":1,"enabled":true}]}\n{"cmd":"config","waterMin":20,"weightMin":100,"gramsPerPortion":20}\n{"cmd":"sync"}'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Center(
            child: Text(
              '自动喂食与远程管控宠物喂食系统 · 手机端 v1.0',
              style: TextStyle(color: kSub, fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final IconData icon;
  const _SectionTitle({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: kSub),
          const SizedBox(width: 6),
          Text(title, style: const TextStyle(color: kSub, fontSize: 12.5, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool number;
  final bool obscure;

  const _Field({
    required this.label,
    required this.controller,
    this.hint,
    this.number = false,
    this.obscure = false,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: number ? TextInputType.number : TextInputType.text,
      obscureText: obscure,
      style: const TextStyle(fontSize: 13.5, color: kInk),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        labelStyle: const TextStyle(fontSize: 12.5, color: kSub),
      ),
    );
  }
}

class _TopicRow extends StatelessWidget {
  final String name;
  final String topic;
  final String direction;
  final Color color;
  const _TopicRow(this.name, this.topic, this.direction, this.color);

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 4, height: 34, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$name · $direction', style: const TextStyle(color: kSub, fontSize: 11)),
              const SizedBox(height: 2),
              SelectableText(topic, style: const TextStyle(color: kInk, fontSize: 13, fontWeight: FontWeight.w600, fontFamily: 'monospace')),
            ],
          ),
        ),
      ],
    );
  }
}

class _CodeBlock extends StatelessWidget {
  final String code;
  const _CodeBlock(this.code);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F3F5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: SelectableText(
        code,
        style: const TextStyle(fontSize: 11.5, height: 1.5, color: kInk, fontFamily: 'monospace'),
      ),
    );
  }
}
