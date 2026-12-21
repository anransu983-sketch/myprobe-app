import 'package:flutter/material.dart';
import 'network_quality_page.dart';
import '../state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/widgets.dart';
import '../ui.dart';

/// 拓扑页（借鉴 RedPot Zero 拓扑 + 异常上榜，需服务端 v6.13+）：
/// 上半「拓扑」：节点互测链路（源节点 TCP 443 测目标节点，每 5 分钟一轮）；
/// 上半「异常」：24h 异常事件榜。互测成功率只是 TCP 互测通的比例，
/// 不是 P2P 直连证明，文案只写「互测成功率」。
class TopologyPage extends StatefulWidget {
  const TopologyPage({super.key});
  @override
  State<TopologyPage> createState() => _TopologyPageState();
}

class _TopologyPageState extends State<TopologyPage> {
  MeshTopology? _topo;
  List<AnomalyItem> _anomalies = [];
  bool _loading = true;
  int _tab = 0; // 0 网络质量 | 1 拓扑 | 2 异常
  int _nqTick = 0;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _nqTick++;
    });
    try {
      final r = await Future.wait([
        AppState.instance.client.getTopology(),
        AppState.instance.client.getAnomalies(),
      ]);
      if (!mounted) return;
      setState(() {
        _topo = r[0] as MeshTopology;
        _anomalies = r[1] as List<AnomalyItem>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showErr(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topo = _topo;
    return Scaffold(
      appBar: GradientAppBar(
        title: '📶 网络',
        fontSize: 18,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _fetch),
        ],
      ),
      body: _loading && topo == null && _tab != 0
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _fetch,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
                children: [
                  _segBar(),
                  const SizedBox(height: 12),
                  if (_tab == 0)
                    NetworkQualityView(refreshTick: _nqTick)
                  else if (_tab == 1) ...[
                    if (topo != null) _statsCard(topo),
                    const SizedBox(height: 12),
                    if (topo != null) ..._linkGroups(topo),
                    if (topo == null)
                      const Center(child: Text('拉取失败，下拉重试')),
                  ] else
                    ..._anomalyList(),
                ],
              ),
            ),
    );
  }

  /// 拓扑 / 异常切换（异常有未读数时带角标）
  Widget _segBar() {
    final n = _anomalies.length;
    return Row(
      children: [
        Expanded(child: _segBtn(0, '网络质量', null)),
        const SizedBox(width: 10),
        Expanded(child: _segBtn(1, '拓扑', null)),
        const SizedBox(width: 10),
        Expanded(
            child: _segBtn(
                2, '异常', n > 0 ? '$n' : null)),
      ],
    );
  }

  Widget _segBtn(int i, String label, String? badge) {
    final sel = _tab == i;
    return InkWell(
      onTap: () => setState(() => _tab = i),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: sel ? BocchiTheme.pinkDeep : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: sel
                  ? BocchiTheme.pinkDeep
                  : BocchiTheme.inkSoft.withOpacity(0.4)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: sel ? Colors.white : BocchiTheme.ink)),
            if (badge != null) ...[
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: sel ? Colors.white : const Color(0xFFE53935),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(badge,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: sel
                            ? const Color(0xFFE53935)
                            : Colors.white)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 四格统计：在线节点 / 链路 / 互测成功率 / 平均延迟
  Widget _statsCard(MeshTopology t) {
    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                    child: _stat('${t.nodesOnline}/${t.nodesTotal}',
                        '在线节点')),
                Expanded(
                    child:
                        _stat('${t.linksOk}/${t.linksTotal}', '链路')),
                Expanded(
                    child: _stat(
                        t.directRate == null
                            ? '--'
                            : '${t.directRate!.toStringAsFixed(0)}%',
                        '互测成功率')),
                Expanded(
                    child: _stat(
                        t.avgLatencyMs == null
                            ? '--'
                            : '${t.avgLatencyMs!.toStringAsFixed(0)} ms',
                        '平均延迟')),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '互测成功率 = 节点间 TCP 443 互测通的比例，每 5 分钟一轮；不是 P2P 直连证明。',
              style:
                  TextStyle(fontSize: 11, color: BocchiTheme.inkSoft),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String v, String label) {
    return Column(
      children: [
        Text(v,
            style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: BocchiTheme.ink)),
        const SizedBox(height: 2),
        Text(label,
            style:
                TextStyle(fontSize: 11, color: BocchiTheme.inkSoft)),
      ],
    );
  }

  /// 按源节点分组的链路卡
  List<Widget> _linkGroups(MeshTopology t) {
    final byFrom = <String, List<MeshLink>>{};
    for (final l in t.links) {
      (byFrom[l.from] ??= []).add(l);
    }
    final nodes = {for (final n in t.nodes) n.id: n};
    final out = <Widget>[];
    for (final entry in byFrom.entries) {
      final src = nodes[entry.key];
      final links = entry.value
        ..sort((a, b) => (a.latencyMs ?? 1e9)
            .compareTo(b.latencyMs ?? 1e9));
      out.add(GlassCard(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _dot(src?.online == true
                      ? const Color(0xFF43A047)
                      : const Color(0xFFE53935)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(src?.name ?? entry.key,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: BocchiTheme.ink)),
                  ),
                  if (src != null && src.ip.isNotEmpty)
                    Text(AppState.instance.showIp(src.ip),
                        style: TextStyle(
                            fontSize: 11,
                            color: BocchiTheme.inkSoft)),
                ],
              ),
              const SizedBox(height: 8),
              ...links.map(_linkRow),
            ],
          ),
        ),
      ));
      out.add(const SizedBox(height: 12));
    }
    if (out.isEmpty) {
      out.add(const Center(child: Text('暂无链路：节点需有公网 IP 才会互测')));
    }
    return out;
  }

  Widget _linkRow(MeshLink l) {
    final Color c;
    final String status;
    final String tail;
    switch (l.status) {
      case 'ok':
        c = const Color(0xFF43A047);
        status = '通';
        final loss = l.lossPct;
        tail = (loss != null && loss > 0)
            ? '${l.latencyMs?.toStringAsFixed(0)} ms · 丢包 ${loss.toStringAsFixed(0)}%'
            : '${l.latencyMs?.toStringAsFixed(0) ?? '--'} ms';
      case 'failed':
        c = const Color(0xFFE53935);
        status = '不通';
        tail = 'TCP 443 三次握手失败';
      case 'stale':
        c = const Color(0xFFFFB300);
        status = '过期';
        tail = l.ts != null ? '${agoText(l.ts!)}的数据' : '数据过期';
      default:
        c = const Color(0xFFB0B0B0);
        status = '未测';
        tail = '等待 agent 上报';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          _dot(c),
          const SizedBox(width: 8),
          Text('→ ${l.toName}',
              style:
                  TextStyle(fontSize: 14, color: BocchiTheme.ink)),
          const Spacer(),
          Text(tail,
              style:
                  TextStyle(fontSize: 12, color: BocchiTheme.inkSoft)),
          const SizedBox(width: 8),
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: c.withOpacity(0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(status,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: c)),
          ),
        ],
      ),
    );
  }

  Widget _dot(Color c) => Container(
        width: 9,
        height: 9,
        decoration:
            BoxDecoration(color: c, shape: BoxShape.circle),
      );

  /// 异常事件榜
  List<Widget> _anomalyList() {
    if (_anomalies.isEmpty) {
      return [
        GlassCard(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('24h 内无异常',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: BocchiTheme.ink)),
                const SizedBox(height: 6),
                Text('已恢复的掉线不上榜，只留在在线时间线里。',
                    style: TextStyle(
                        fontSize: 12, color: BocchiTheme.inkSoft)),
              ],
            ),
          ),
        ),
      ];
    }
    return _anomalies.map((a) {
      final high = a.isHigh;
      final c = high
          ? const Color(0xFFE53935)
          : const Color(0xFFFFB300);
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: GlassCard(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 4,
                  height: 44,
                  decoration: BoxDecoration(
                    color: c,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(a.title,
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: BocchiTheme.ink)),
                          ),
                          Text(agoText(a.ts),
                              style: TextStyle(
                                  fontSize: 11,
                                  color: BocchiTheme.inkSoft)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(a.detail,
                          style: TextStyle(
                              fontSize: 12,
                              color: BocchiTheme.inkSoft)),
                      const SizedBox(height: 4),
                      Text(_kindLabel(a.kind),
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: c)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }).toList();
  }

  String _kindLabel(String kind) {
    switch (kind) {
      case 'offline':
        return '掉线 · 严重';
      case 'route_change':
        return '路由变化';
      case 'mesh_down':
        return '互测不通 · 严重';
      case 'mesh_loss':
        return '互测高丢包';
      case 'disk_high':
        return '磁盘告急';
      default:
        return kind;
    }
  }
}
