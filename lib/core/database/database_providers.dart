import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/database/table_change_bus.dart';
import 'package:sqflite/sqflite.dart';

/// Opened in `bootstrap` (and in tests) and overridden.
final databaseProvider = Provider<Database>(
  (ref) => throw UnimplementedError('databaseProvider not overridden'),
);

final tableChangeBusProvider = Provider<TableChangeBus>((ref) {
  final bus = TableChangeBus();
  ref.onDispose(bus.dispose);
  return bus;
});
