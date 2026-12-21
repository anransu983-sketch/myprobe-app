import 'package:flutter/material.dart';
import '../state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/widgets.dart';

/// 网络质量看板（借鉴 jbxx.de/network-quality，服务端 v6.14+）：
/// 一条线路 = 节点 × 运营商（电信/联通/移动），数据源是 agent 每 5 分钟
/// ICMP 全国三网 DNS 的 netq 采样（非分省）。总览在线/线路/问题数，
/// 时间范围 1h–30d + 晚高峰（近 7 天北京时间 20–24 点），搜索、筛选、
/// 排序、状态色块（点按看该时段）、勾选 2–6 台横向对比、按运营商/按线路
/// 两种视图。综合质量分只看丢包/可用率/抖动，不看绝对延迟（距离≠质量），
/// 公式由服务端返回并在页脚展示。老服务端无此接口时明说需升级，不造数据。
class NetworkQualityView extends StatefulWidget {
  /// 父页下拉刷新时递增，触发重新拉取
  final int refreshTick;
  const NetworkQualityView({super.key, this.refreshTick = 0});
  @override
  State<NetworkQualityView> createState() => _NetworkQualityViewState();
}

const _ispNames = {'telecom': '电信', 'unicom': '联通', 'mobile': '移动'};
const _ispOrder = ['telecom', 'unicom', 'mobile'];
const _ranges = [
  ('1h', '1小时'),
  ('6h', '6小时'),
  ('24h', '24小时'),
  ('7d', '7天'),
  ('30d', '30天'),
  ('peak', '晚高峰'),
];
const _sorts = [
  ('quality', '综合质量'),
  ('latency', '平均延迟'),
  ('loss', '丢包率'),
  ('jitter', '抖动'),
  ('anomaly', '最近异常'),
  ('name', '节点名称'),
];

class _NetworkQualityViewState extends State<NetworkQualityView> {
  NetworkQuality? _data;
  bool _loading = true;
  String? _error;
  String _range = '24h';
  String _query = '';
  String _filter = 'all'; // all | online | offline | problem
  String _sort = 'quality';
  bool _sortDesc = true; // 质量/最近异常默认降序，延迟/丢包/抖动切过去时自动改升序
  bool _byLine = false; // false 按运营商（节点卡）| true 按线路（平铺）
  final Set<String> _compare = {};

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void didUpdateWidget(NetworkQualityView old) {
    super.didUpdateWidget(old);
    if (old.refreshTick != widget.refreshTick) _fetch();
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await AppState.instance.client
          .getNetworkQuality(range: _range);
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
        _compare.removeWhere((id) => !d.nodes.any((n) => n.id == id));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  List<NqNode> get _visible {
    final d = _data;
    if (d == null) return [];
    var list = d.nodes.where((n) {
      if (_query.isNotEmpty &&
          !n.displayName.toLowerCase().contains(_query.toLowerCase()) &&
          !n.id.toLowerCase().contains(_query.toLowerCase())) {
        return false;
      }
      switch (_filter) {
        case 'online':
          return n.online;
        case 'offline':
          return !n.online;
        case 'problem':
          return n.problemLines > 0;
        default:
          return true;
      }
    }).toList();
    double keyOf(NqNode n) {
      switch (_sort) {
        case 'latency':
          return n.avgLat ?? 1e9;
        case 'loss':
          return n.meanLoss ?? 1e9;
        case 'jitter':
          return n.meanJitter ?? 1e9;
        case 'anomaly':
          return (n.lastAnomalyTs ?? 0).toDouble();
        default:
          return n.quality ?? -1;
      }
    }

    list.sort((a, b) {
      // 离线节点永远沉底，不参与名次竞争
      if (a.online != b.online) return a.online ? -1 : 1;
      final c = _sort == 'name'
          ? a.displayName.compareTo(b.displayName)
          : keyOf(a).compareTo(keyOf(b));
      return _sortDesc ? -c : c;
    });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _data == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_data == null) {
      return GlassCard(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text(
                '网络质量接口拉不到（$_error）\n需要服务端 v6.14+，升级服务端后再看。',
                textAlign: TextAlign.center,
                style: TextStyle(color: BocchiTheme.inkSoft, fontSize: 13),
              ),
              const SizedBox(height: 10),
              OutlinedButton(onPressed: _fetch, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    final d = _data!;
    final visible = _visible;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _statsCard(d),
        const SizedBox(height: 10),
        _chipRow(
          _ranges
              .map((r) => (r.$1, r.$2, _range == r.$1, () {
                    if (_range == r.$1) return;
                    setState(() => _range = r.$1);
                    _fetch();
                  }))
              .toList(),
        ),
        const SizedBox(height: 10),
        TextField(
          decoration: InputDecoration(
            hintText: '搜索节点…',
            prefixIcon: const Icon(Icons.search, size: 20),
            isDense: true,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12)),
          ),
          onChanged: (v) => setState(() => _query = v.trim()),
        ),
        const SizedBox(height: 10),
        _chipRow([
          ('all', '全部节点', _filter == 'all',
              () => setState(() => _filter = 'all')),
          ('online', '仅在线', _filter == 'online',
              () => setState(() => _filter = 'online')),
          ('offline', '仅离线', _filter == 'offline',
              () => setState(() => _filter = 'offline')),
          (
            'problem',
            '只看问题${d.linesProblem > 0 ? ' (${d.linesProblem})' : ''}',
            _filter == 'problem',
            () => setState(() => _filter = 'problem')
          ),
        ]),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _chipRow(
                _sorts
                    .map((s) => (s.$1, s.$2, _sort == s.$1, () {
                          setState(() {
                            _sort = s.$1;
                            // 质量/最近异常越大越靠前，其余越小越靠前
                            _sortDesc =
                                s.$1 == 'quality' || s.$1 == 'anomaly';
                          });
                        }))
                    .toList(),
              ),
            ),
            IconButton(
              tooltip: _sortDesc ? '降序' : '升序',
              icon: Icon(
                  _sortDesc ? Icons.arrow_downward : Icons.arrow_upward,
                  size: 18),
              onPressed: () => setState(() => _sortDesc = !_sortDesc),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: _chipRow([
                ('carrier', '按运营商', !_byLine,
                    () => setState(() => _byLine = false)),
                ('line', '按线路', _byLine,
                    () => setState(() => _byLine = true)),
              ]),
            ),
            Text('对比 (${_compare.length}/6)',
                style:
                    TextStyle(fontSize: 12, color: BocchiTheme.inkSoft)),
            if (_compare.isNotEmpty)
              TextButton(
                onPressed: () => setState(_compare.clear),
                child: const Text('清空'),
              ),
          ],
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        const SizedBox(height: 10),
        if (_compare.length >= 2) ...[
          _compareCard(d),
          const SizedBox(height: 12),
        ],
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text(
                _filter == 'problem' ? '没有问题线路 ✓' : '没有符合条件的节点',
                style: TextStyle(color: BocchiTheme.inkSoft),
              ),
            ),
          )
        else if (_byLine)
          ..._lineCards(visible)
        else
          ...visible.map((n) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _nodeCard(n),
              )),
        Text(
          '数据源：agent 每 5 分钟 ICMP 全国三网 DNS（非分省），保留 30 天。'
          '晚高峰 = 近 7 天北京时间 20–24 点。\n'
          '综合质量分 = ${d.qualityFormula}（不看绝对延迟，距离远不等于线路差）。\n'
          '问题判定：在线节点出现采样过期、最新丢包≥20%、平均丢包≥5% 或可用率<95%。',
          style: TextStyle(fontSize: 11, color: BocchiTheme.inkSoft),
        ),
      ],
    );
  }

  Widget _chipRow(List<(String, String, bool, VoidCallback)> chips) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final c in chips) ...[
            ChoiceChip(
              label: Text(c.$2, style: const TextStyle(fontSize: 12)),
              selected: c.$3,
              onSelected: (_) => c.$4(),
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _statsCard(NetworkQuality d) {
    Widget stat(String v, String label, {Color? color}) => Expanded(
          child: Column(
            children: [
              Text(v,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: color ?? BocchiTheme.ink)),
              const SizedBox(height: 2),
              Text(label,
                  style:
                      TextStyle(fontSize: 11, color: BocchiTheme.inkSoft)),
            ],
          ),
        );
    return GlassCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            stat('${d.nodesOnline}/${d.nodesTotal}', '在线节点'),
            stat('${d.linesTotal}', '线路'),
            stat('${d.linesProblem}', '问题线路',
                color: d.linesProblem > 0
                    ? const Color(0xFFE53935)
                    : const Color(0xFF43A047)),
            stat(
                _range == 'peak'
                    ? '晚高峰'
                    : _ranges.firstWhere((r) => r.$1 == _range).$2,
                '时间范围'),
          ],
        ),
      ),
    );
  }

  Color _qualityColor(double? q) {
    if (q == null) return BocchiTheme.inkSoft;
    if (q >= 90) return const Color(0xFF43A047);
    if (q >= 70) return const Color(0xFFFB8C00);
    return const Color(0xFFE53935);
  }

  String _fmt(double? v, String unit, {int digits = 0}) =>
      v == null ? '--' : '${v.toStringAsFixed(digits)}$unit';

  Widget _nodeCard(NqNode n) {
    final inCompare = _compare.contains(n.id);
    return GlassCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: n.online
                        ? const Color(0xFF43A047)
                        : const Color(0xFFE53935),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(n.displayName,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: BocchiTheme.ink)),
                ),
                if (!n.online)
                  Text('离线 · ${agoText(n.lastSeen)}',
                      style: TextStyle(
                          fontSize: 11, color: BocchiTheme.inkSoft))
                else if (n.problemLines > 0)
                  Text('${n.problemLines} 条问题',
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFFE53935))),
                const SizedBox(width: 8),
                Text(_fmt(n.quality, ' 分'),
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: _qualityColor(n.quality))),
                const SizedBox(width: 4),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10),
                    backgroundColor:
                        inCompare ? BocchiTheme.pinkDeep : null,
                    foregroundColor: inCompare ? Colors.white : null,
                  ),
                  onPressed: () => setState(() {
                    if (inCompare) {
                      _compare.remove(n.id);
                    } else if (_compare.length < 6) {
                      _compare.add(n.id);
                    }
                  }),
                  child: const Text('对比', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final isp in _ispOrder)
              if (n.carriers[isp] != null)
                _carrierRow(n, isp, n.carriers[isp]!),
          ],
        ),
      ),
    );
  }

  Widget _carrierRow(NqNode n, String isp, NqLine line) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 36,
                child: Text(_ispNames[isp]!,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: line.problem
                            ? const Color(0xFFE53935)
                            : BocchiTheme.ink)),
              ),
              Expanded(
                child: Text(
                  line.samples == 0
                      ? '无采样'
                      : '平均 ${_fmt(line.avgLat, 'ms')} · 丢包 ${_fmt(line.avgLoss, '%', digits: 1)}'
                          ' · 抖动 ${_fmt(line.jitter, 'ms')}',
                  style:
                      TextStyle(fontSize: 12, color: BocchiTheme.inkSoft),
                ),
              ),
              Text(_fmt(line.quality, ''),
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: _qualityColor(line.quality))),
            ],
          ),
          if (line.problem)
            Padding(
              padding: const EdgeInsets.only(left: 36, top: 2),
              child: Text(line.problemReasons.join(' · '),
                  style: const TextStyle(
                      fontSize: 11, color: Color(0xFFE53935))),
            ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 36),
            child: _bucketBar(n, isp, line),
          ),
        ],
      ),
    );
  }

  /// 状态色块条：绿正常 / 橙警告 / 红异常 / 灰无采样，点按看该时段明细
  Widget _bucketBar(NqNode n, String isp, NqLine line) {
    Color colorOf(String s) {
      switch (s) {
        case 'ok':
          return const Color(0xFF43A047);
        case 'warn':
          return const Color(0xFFFB8C00);
        case 'bad':
          return const Color(0xFFE53935);
        default:
          return BocchiTheme.inkSoft.withValues(alpha: 0.25);
      }
    }

    return Row(
      children: [
        for (final b in line.buckets)
          Expanded(
            child: GestureDetector(
              onTap: () => _showBucket(n, isp, b),
              child: Container(
                height: 14,
                margin: const EdgeInsets.only(right: 2),
                decoration: BoxDecoration(
                  color: colorOf(b.status),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _showBucket(NqNode n, String isp, NqBucket b) {
    final t = DateTime.fromMillisecondsSinceEpoch(b.ts * 1000);
    String two(int v) => v.toString().padLeft(2, '0');
    final when =
        '${t.month}月${t.day}日 ${two(t.hour)}:${two(t.minute)} 起';
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('${n.displayName} · ${_ispNames[isp]}',
            style: const TextStyle(fontSize: 16)),
        content: Text(b.samples == 0
            ? '$when\n该时段无采样'
            : '$when\n采样 ${b.samples} 次\n'
                '平均延迟 ${_fmt(b.avgLat, 'ms', digits: 1)}\n'
                '平均丢包 ${_fmt(b.avgLoss, '%', digits: 1)}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('好')),
        ],
      ),
    );
  }

  /// 按线路视图：全部线路平铺，按当前排序口径排（线路级指标）
  List<Widget> _lineCards(List<NqNode> nodes) {
    final lines = <(NqNode, String, NqLine)>[
      for (final n in nodes)
        for (final isp in _ispOrder)
          if (n.carriers[isp] != null) (n, isp, n.carriers[isp]!),
    ];
    double keyOf((NqNode, String, NqLine) e) {
      switch (_sort) {
        case 'latency':
          return e.$3.avgLat ?? 1e9;
        case 'loss':
          return e.$3.avgLoss ?? 1e9;
        case 'jitter':
          return e.$3.jitter ?? 1e9;
        case 'anomaly':
          return (e.$3.lastAnomalyTs ?? 0).toDouble();
        default:
          return e.$3.quality ?? -1;
      }
    }

    lines.sort((a, b) {
      if (a.$1.online != b.$1.online) return a.$1.online ? -1 : 1;
      final c = _sort == 'name'
          ? '${a.$1.displayName}${a.$2}'.compareTo('${b.$1.displayName}${b.$2}')
          : keyOf(a).compareTo(keyOf(b));
      return _sortDesc ? -c : c;
    });
    return [
      for (final e in lines)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GlassCard(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                            '${e.$1.displayName} · ${_ispNames[e.$2]}',
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: BocchiTheme.ink)),
                      ),
                      if (!e.$1.online)
                        Text('离线',
                            style: TextStyle(
                                fontSize: 11,
                                color: BocchiTheme.inkSoft)),
                    ],
                  ),
                  _carrierRow(e.$1, e.$2, e.$3),
                ],
              ),
            ),
          ),
        ),
    ];
  }

  /// 横向对比表：勾选的 2–6 台，逐运营商比质量/延迟/丢包/抖动
  Widget _compareCard(NetworkQuality d) {
    final sel = d.nodes.where((n) => _compare.contains(n.id)).toList();
    Widget cell(String v, {bool bold = false, Color? color}) => Expanded(
          child: Text(v,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                  color: color ?? BocchiTheme.ink)),
        );
    return GlassCard(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('横向对比（${sel.length} 台）',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: BocchiTheme.ink)),
            const SizedBox(height: 8),
            Row(children: [
              const SizedBox(width: 52),
              for (final n in sel) cell(n.displayName, bold: true),
            ]),
            const Divider(height: 16),
            Row(children: [
              const SizedBox(
                  width: 52, child: Text('综合', style: TextStyle(fontSize: 12))),
              for (final n in sel)
                cell(_fmt(n.quality, ''),
                    bold: true, color: _qualityColor(n.quality)),
            ]),
            for (final isp in _ispOrder) ...[
              const SizedBox(height: 6),
              Row(children: [
                SizedBox(
                    width: 52,
                    child: Text(_ispNames[isp]!,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold))),
                for (final n in sel)
                  cell(_fmt(n.carriers[isp]?.quality, ''),
                      color: _qualityColor(n.carriers[isp]?.quality)),
              ]),
              Row(children: [
                SizedBox(
                    width: 52,
                    child: Text('  延迟',
                        style: TextStyle(
                            fontSize: 11, color: BocchiTheme.inkSoft))),
                for (final n in sel)
                  cell(_fmt(n.carriers[isp]?.avgLat, 'ms')),
              ]),
              Row(children: [
                SizedBox(
                    width: 52,
                    child: Text('  丢包',
                        style: TextStyle(
                            fontSize: 11, color: BocchiTheme.inkSoft))),
                for (final n in sel)
                  cell(_fmt(n.carriers[isp]?.avgLoss, '%', digits: 1)),
              ]),
              Row(children: [
                SizedBox(
                    width: 52,
                    child: Text('  抖动',
                        style: TextStyle(
                            fontSize: 11, color: BocchiTheme.inkSoft))),
                for (final n in sel)
                  cell(_fmt(n.carriers[isp]?.jitter, 'ms')),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}
