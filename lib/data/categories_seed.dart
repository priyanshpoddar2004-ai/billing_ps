import 'package:sqflite_common/sqlite_api.dart';

/// Primary categories, in the order the shop wants them shown.
const List<(String, String)> primaryCategories = [
  ('tmt', 'TMT'),
  ('pipes', 'Pipes'),
  ('cpvc', 'CPVC'),
  ('upvc', 'UPVC'),
  ('roofing', 'Roofing'),
  ('hardware', 'Hardware'),
  ('esso', 'Esso'),
  ('jaquar', 'Jaquar'),
  ('lycos', 'Lycos'),
  ('carpet', 'Carpet'),
];

/// (id, name, primary category id)
const List<(String, String, String)> secondaryCategories = [
  ('local-tmt', 'Local TMT', 'tmt'),
  ('elegant-tmt', 'Elegant TMT', 'tmt'),
  ('local-pipes', 'Local Pipes', 'pipes'),
  ('tata-structura', 'Tata Structura', 'pipes'),
  ('bhushan-sheets', 'Bhushan Sheets', 'roofing'),
  ('tata-sheets', 'Tata Sheets', 'roofing'),
];

Future<void> seedCategoriesIfEmpty(Database db) async {
  final n = (await db.rawQuery('SELECT COUNT(*) AS c FROM category')).first['c'] as int;
  if (n > 0) return;
  await db.transaction((t) async {
    var order = 0;
    for (final c in primaryCategories) {
      await t.execute('INSERT INTO category(id, name, parent_id, sort_order) VALUES (?,?,NULL,?)', [c.$1, c.$2, order++]);
    }
    for (final c in secondaryCategories) {
      await t.execute('INSERT INTO category(id, name, parent_id, sort_order) VALUES (?,?,?,?)', [c.$1, c.$2, c.$3, order++]);
    }
  });
}
