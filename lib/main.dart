// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

void main() => runApp(const PosApp());

/// Foundation build. The billing UI, local database and sync are added in later steps.
class PosApp extends StatelessWidget {
  const PosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Prahlad Stores POS',
      theme: ThemeData(colorSchemeSeed: const Color(0xFFB83C0A), useMaterial3: true),
      home: const Scaffold(
        body: Center(child: Text('PRAHLAD STORES POS - foundation build')),
      ),
    );
  }
}
