import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

@DriftDatabase(include: {'schema.drift'})
class AppDatabase extends _$AppDatabase {
  /// Pass an in-memory executor in tests: AppDatabase(NativeDatabase.memory()).
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'shopbill'));

  /// Keep at 1 while you test with fake data on your own phone.
  /// From the first REAL bill on your dad's phone, every schema change needs a
  /// numbered migration in onUpgrade (plan section 7.8).
  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async => m.createAll(), // tables, indexes and triggers from schema.drift
        beforeOpen: (details) async {
          // Must run on EVERY launch, outside any transaction.
          await customStatement('PRAGMA foreign_keys = ON;');
          await customStatement('PRAGMA journal_mode = WAL;');
        },
      );
}
