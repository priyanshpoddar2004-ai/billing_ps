import 'package:sqflite_common/sqlite_api.dart';

import 'schema.dart';

/// Creates every table and trigger. Used by the app and by tests.
Future<void> createLocalSchema(Database db) async {
  for (final stmt in localSchema) {
    await db.execute(stmt);
  }
}

/// Opens (or creates) the local database. singleInstance is off so that every call
/// returns its own database; this keeps in-memory test databases separate.
Future<Database> openLocalDb(DatabaseFactory factory, String path) {
  return factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 1,
      singleInstance: false,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) => createLocalSchema(db),
    ),
  );
}
