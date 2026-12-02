import 'dart:convert';

import 'ledger.dart';

bool sameLedger(Ledger a, Ledger b) => _equal(a.toJson(), b.toJson());

bool _equal(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((key) => b.containsKey(key) && _equal(a[key], b[key]));
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        Iterable<int>.generate(a.length).every((i) => _equal(a[i], b[i]));
  }
  return a == b;
}

Object? _mergeValue(Object? base, Object? local, Object? remote) {
  if (_equal(local, remote) || _equal(base, remote)) return local;
  if (_equal(base, local)) return remote;
  throw const FormatException('账本在两台设备上同时修改');
}

Map<String, Object?> _mergeMap(
  Map<String, Object?> base,
  Map<String, Object?> local,
  Map<String, Object?> remote,
) {
  final merged = <String, Object?>{};
  for (final key in {...base.keys, ...local.keys, ...remote.keys}) {
    final value = _mergeValue(base[key], local[key], remote[key]);
    if (value != null) merged[key] = value;
  }
  return merged;
}

List<Object?> _mergeRecords(
  List base,
  List local,
  List remote, {
  required bool ordered,
}) {
  if (_equal(base, local)) return List<Object?>.from(remote);
  if (_equal(base, remote)) return List<Object?>.from(local);
  Map<String, Object?> index(List records) => {
    for (final record in records.cast<Map<String, dynamic>>())
      record['id'] as String: record,
  };
  final old = index(base);
  final here = index(local);
  final there = index(remote);
  final merged = _mergeMap(old, here, there);
  if (!ordered) return merged.values.toList();
  final common = old.keys
      .toSet()
      .intersection(here.keys.toSet())
      .intersection(there.keys.toSet());
  final oldOrder = old.keys.where(common.contains).toList();
  final localOrder = here.keys.where(common.contains).toList();
  final remoteOrder = there.keys.where(common.contains).toList();
  final order = _mergeValue(oldOrder, localOrder, remoteOrder);
  final preferred = !_equal(oldOrder, remoteOrder) && _equal(order, remoteOrder)
      ? there
      : here;
  return [
    for (final id in {...preferred.keys, ...here.keys, ...there.keys})
      if (merged.containsKey(id)) merged[id],
  ];
}

/// A null result requires a user choice. Referenced accounts, categories and
/// import batches must still pass the same validation used for local restores.
Ledger? mergeLedgers(Ledger? baseline, Ledger local, Ledger? remote) {
  if (remote == null || sameLedger(local, remote)) return local;
  if (baseline == null) {
    return sameLedger(local, Ledger.empty()) ? remote : null;
  }
  if (sameLedger(local, baseline)) return remote;
  if (sameLedger(remote, baseline)) return local;
  final base = baseline.toJson();
  final here = local.toJson();
  final there = remote.toJson();
  try {
    final merged = <String, Object?>{
      'version': 3,
      for (final field in [
        'accounts',
        'entries',
        'categories',
        'importBatches',
      ])
        field: _mergeRecords(
          base[field] as List,
          here[field] as List,
          there[field] as List,
          ordered: field == 'categories' || field == 'accounts',
        ),
      'budgets': _mergeMap(baseline.budgets, local.budgets, remote.budgets),
    };
    final accounts = (merged['accounts'] as List).cast<Map<String, dynamic>>();
    if (accounts.isEmpty) return null;
    final ids = accounts.map((a) => a['id']).toSet();
    merged['lastAccountId'] = [
      if (local.lastAccountId != baseline.lastAccountId) local.lastAccountId,
      remote.lastAccountId,
      local.lastAccountId,
      accounts.first['id'],
    ].firstWhere(ids.contains);
    return Ledger.decode(jsonEncode(merged));
  } on FormatException {
    return null;
  }
}
