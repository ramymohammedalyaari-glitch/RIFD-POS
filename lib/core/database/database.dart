import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
part 'database.g.dart';

/// قاعدة البيانات: الجداول معرفة بـ SQL في schema.drift
@DriftDatabase(include: {'schema.drift'})
class AppDb extends _$AppDb {
  AppDb([QueryExecutor? e]) : super(e ?? driftDatabase(name: 'rifd'));
  @override
  int get schemaVersion => 1;
  @override
  MigrationStrategy get migration => MigrationStrategy(
      beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'));
}
