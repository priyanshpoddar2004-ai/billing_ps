// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'data/demo_seed.dart';
import 'data/local_db.dart';
import 'ui/billing_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // pos2.db: a fresh database that includes the category tables (the first build used pos.db).
  final db = await openLocalDb(databaseFactory, p.join(await getDatabasesPath(), 'pos2.db'));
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
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: brandBlue).copyWith(secondary: brandAmber),
        scaffoldBackgroundColor: const Color(0xFFF1F4FA),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: brandBlue,
          surfaceTintColor: Colors.white,
        ),
      ),
      home: BillingScreen(db: db, ctx: ctx),
    );
  }
}
