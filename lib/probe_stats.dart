// 拨测数据的小统计（中位/均值/抖动），详情页、持续监测页共用。
// 所有函数只算已有数据：空列表返回 null，调用方写 未测/--，不编数。
import 'dart:math' as math;

import 'package:myprobe_app/models.dart';

/// 三网运营商键 → 中文名（与 node_detail_page 的 _ispNames 同口径）。
const Map<String, String> ispNames = {
  'telecom': '电信',
  'unicom': '联通',
  'mobile': '移动',
};

/// 中位数；空返回 null。
double? medianOf(Iterable<double?> values) {
  final vs = values.whereType<double>().toList()..sort();
  if (vs.isEmpty) return null;
  final n = vs.length;
  if (n.isOdd) return vs[n ~/ 2];
  return (vs[n ~/ 2 - 1] + vs[n ~/ 2]) / 2;
}

/// 均值；空返回 null。
double? meanOf(Iterable<double?> values) {
  final vs = values.whereType<double>().toList();
  if (vs.isEmpty) return null;
  return vs.reduce((a, b) => a + b) / vs.length;
}

/// 抖动 = 总体标准差（与 PickMyVPS 的 Jitter 同口径：同一批采样的离散度）；
/// 空或只有 1 个点返回 null。
double? stddevOf(Iterable<double?> values) {
  final vs = values.whereType<double>().toList();
  if (vs.length < 2) return null;
  final m = vs.reduce((a, b) => a + b) / vs.length;
  var sum = 0.0;
  for (final v in vs) {
    sum += (v - m) * (v - m);
  }
  return math.sqrt(sum / vs.length);
}

/// 某地区某运营商的拨测行（探针名以运营商结尾，如“广东移动”）。
NodeProbe? probeForRegionCarrier(
    List<NodeProbe> probes, String region, String carrierName) {
  for (final p in probes) {
    if (p.name == '$region$carrierName' ||
        (p.name.startsWith(region) && p.name.endsWith(carrierName))) {
      return p;
    }
  }
  return null;
}

/// 某地区三网中位延迟（运营商键 → 中位 ms；未锁定的运营商不进 map）。
/// 中位只取已锁定的 histLat（近 22 次采样）；协议/采样时间/样本数
/// 任一不齐时不给中位结论，调用方显示未锁定/样本不足/数据过期。
Map<String, double> medianLatencyByRegion(
    List<NodeProbe> probes, String region) {
  final out = <String, double>{};
  for (final entry in ispNames.entries) {
    final p = probeForRegionCarrier(probes, region, entry.value);
    if (p == null) continue;
    if (!probeProvenance(p, requireSamples: true).locked) continue;
    final med = medianOf(p.histLat);
    if (med != null) out[entry.key] = med;
  }
  return out;
}

/// 拨测结论锁定状态：协议、采样时间和样本数都齐才算 locked。
enum ProbeLockState { locked, unlocked, insufficient, stale }

class ProbeProvenance {
  final ProbeLockState state;
  final String? protocolLabel;
  final String sampleTimeText;
  final String sampleTimeShort;
  final int sampleCount;
  final String reasonText;
  const ProbeProvenance({
    required this.state,
    required this.protocolLabel,
    required this.sampleTimeText,
    required this.sampleTimeShort,
    required this.sampleCount,
    required this.reasonText,
  });

  bool get locked => state == ProbeLockState.locked;

  String get statusText {
    if (state == ProbeLockState.locked) return '已锁定';
    if (state == ProbeLockState.stale) return '数据过期';
    if (state == ProbeLockState.insufficient) return '样本不足';
    return '未锁定';
  }

  String get provenanceText {
    if (locked) {
      return '来源：拨测任务 · 协议：$protocolLabel · 采样：$sampleTimeText · 样本：$sampleCount';
    }
    return '$statusText：$reasonText';
  }

  String get shortText {
    if (locked) return '$protocolLabel · $sampleTimeShort';
    if (state == ProbeLockState.stale) return '采样 $sampleTimeShort';
    return statusText;
  }
}

const int probeFreshSeconds = 300;
const int minProbeSamples = 3;

String? protocolLabelOf(String? type) {
  final t = type?.trim().toLowerCase();
  if (t == null || t.isEmpty) return null;
  if (t == 'tcp') return 'TCP';
  if (t == 'ping') return 'ICMP';
  if (t == 'http') return 'HTTP';
  return t.toUpperCase();
}

int? _probeTsSeconds(int? ts) {
  if (ts == null || ts <= 0) return null;
  return ts > 1000000000000 ? ts ~/ 1000 : ts;
}

String _fmtProbeTs(int? ts) {
  final sec = _probeTsSeconds(ts);
  if (sec == null) return '无采样时间';
  final d = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.month}/${d.day} ${two(d.hour)}:${two(d.minute)}';
}

String _fmtProbeTsShort(int? ts) {
  final sec = _probeTsSeconds(ts);
  if (sec == null) return '--:--';
  final d = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.hour)}:${two(d.minute)}';
}

ProbeProvenance probeProvenance(NodeProbe? p,
    {bool requireSamples = false, DateTime? now}) {
  if (p == null) {
    return const ProbeProvenance(
      state: ProbeLockState.insufficient,
      protocolLabel: null,
      sampleTimeText: '无采样时间',
      sampleTimeShort: '--:--',
      sampleCount: 0,
      reasonText: '无拨测样本',
    );
  }
  final count = p.histLat.whereType<double>().length;
  final proto = protocolLabelOf(p.type);
  final tsText = _fmtProbeTs(p.ts);
  final tsShort = _fmtProbeTsShort(p.ts);
  ProbeProvenance make(ProbeLockState state, String reason) =>
      ProbeProvenance(
        state: state,
        protocolLabel: proto,
        sampleTimeText: tsText,
        sampleTimeShort: tsShort,
        sampleCount: count,
        reasonText: reason,
      );
  if (proto == null) return make(ProbeLockState.unlocked, '协议缺失');
  final sec = _probeTsSeconds(p.ts);
  if (sec == null) return make(ProbeLockState.unlocked, '采样时间缺失');
  final nowSec =
      (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
  final age = nowSec - sec;
  if (age < -300) return make(ProbeLockState.unlocked, '采样时间异常');
  if (age > probeFreshSeconds) {
    return make(ProbeLockState.stale, '采样已过期');
  }
  if (requireSamples && count < minProbeSamples) {
    return make(
        ProbeLockState.insufficient, '样本 $count/$minProbeSamples');
  }
  if (!requireSamples && p.latencyMs == null && p.lossPct == null) {
    return make(ProbeLockState.insufficient, '最新样本缺失');
  }
  return make(ProbeLockState.locked, '已锁定');
}

String lockedProbeText(NodeProbe? p, double? value,
    {String unit = 'ms', int digits = 1, bool requireSamples = false}) {
  if (value == null) return '--';
  final prov = probeProvenance(p, requireSamples: requireSamples);
  if (!prov.locked) return prov.statusText;
  return '${value.toStringAsFixed(digits)}$unit';
}

double? lockedLatencyValue(NodeProbe? p) {
  if (p == null) return null;
  return probeProvenance(p).locked ? p.latencyMs : null;
}

const int netqFreshSeconds = 900;

/// netq 最新采样文案：netq 由 agent 用 ping 采集，协议为 ICMP；只有
/// latest.ts 新鲜时才显示延迟，并带采样时刻。ts 缺失/异常写未锁定，
/// 过期写数据过期，无 latest/lat 写样本不足。
String netqLatestText(Map<String, dynamic>? latest, {int digits = 1}) {
  final latRaw = latest?['lat'];
  if (latRaw is! num) return '样本不足';
  final tsRaw = latest?['ts'];
  final sec = _probeTsSeconds(tsRaw is num ? tsRaw.toInt() : null);
  if (sec == null) return '未锁定';
  final age = DateTime.now().millisecondsSinceEpoch ~/ 1000 - sec;
  if (age < -300) return '未锁定';
  if (age > netqFreshSeconds) return '数据过期';
  return '${latRaw.toDouble().toStringAsFixed(digits)}ms · ICMP · ${_fmtProbeTsShort(sec)}';
}

String regionLatencyProvenanceText(
    List<NodeProbe> probes, String region) {
  String? proto;
  int? latestSec;
  final counts = <int>[];
  for (final entry in ispNames.entries) {
    final p = probeForRegionCarrier(probes, region, entry.value);
    final prov = probeProvenance(p, requireSamples: true);
    if (!prov.locked) {
      return '${entry.value}${prov.statusText}：${prov.reasonText}';
    }
    if (proto == null) {
      proto = prov.protocolLabel;
    } else if (proto != prov.protocolLabel) {
      proto = '混合';
    }
    final sec = _probeTsSeconds(p?.ts);
    if (sec != null && (latestSec == null || sec > latestSec)) {
      latestSec = sec;
    }
    counts.add(prov.sampleCount);
  }
  return '来源：拨测任务 · 协议：$proto · 采样：${_fmtProbeTs(latestSec)} · 样本：${counts.join('/')}';
}
