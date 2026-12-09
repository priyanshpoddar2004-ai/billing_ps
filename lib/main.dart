// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'data/demo_seed.dart';
import 'data/local_db.dart';
import 'ui/billing_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await openLocalDb(databaseFactory, p.join(await getDatabasesPath(), 'pos.db'));
  final ctx = await seedDemoIfEmpty(db);
  runApp(PosApp(db: db, ctx: ctx));
}

class PosApp extends StatelessWidget {
  final Database db;
  final DeviceContext ctx;
  const PosApp({super.key, required this.db, required this.ctx});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Prahlad Stores POS',
      theme: ThemeData(colorSchemeSeed: const Color(0xFFB83C0A), useMaterial3: true),
      home: BillingScreen(db: db, ctx: ctx),
    );
  }
}
