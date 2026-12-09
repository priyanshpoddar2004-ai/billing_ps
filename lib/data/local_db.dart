import 'package:sqflite_common/sqlite_api.dart';

import 'schema.dart';

/// Creates every table and trigger. Used by the app and by tests.
Future<void> createLocalSchema(Database db) async {
  for (final stmt in localSchema) {
    await db.execute(stmt);
  }
}

Future<Database> openLocalDb(DatabaseFactory factory, String path) {
  return factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) => createLocalSchema(db),
    ),
  );
}
