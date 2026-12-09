// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../core/qty.dart';
import '../core/tax.dart';
import '../data/billing_repo.dart';
import '../data/catalog_repo.dart';
import '../data/demo_seed.dart';
import '../printing/receipt.dart';

class CartLine {
  final Sku sku;
  int qtyMilli;
  CartLine(this.sku, this.qtyMilli);
}

class BillingScreen extends StatefulWidget {
  final Database db;
  final DeviceContext ctx;
  const BillingScreen({super.key, required this.db, required this.ctx});

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  final _search = TextEditingController();
  final _discount = TextEditingController(text: '0');
  List<Sku> _results = [];
  final List<CartLine> _cart = [];
  String _method = 'CASH';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _runSearch('');
  }

  @override
  void dispose() {
    _search.dispose();
    _discount.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String q) async {
    final r = await searchSkus(widget.db, q);
    if (mounted) setState(() => _results = r);
  }

  int get _discountBp {
    final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(_discount.text.trim());
    if (m == null) return 0;
    return int.parse(m.group(1)!) * 100 + int.parse((m.group(2) ?? '0').padRight(2, '0'));
  }

  InvoiceOut? get _totals {
    if (_cart.isEmpty) return null;
    final bp = _discountBp;
    if (bp > 10000) return null;
    return computeInvoice(
      [for (final l in _cart) LineIn(qtyMilli: l.qtyMilli, ratePaise: l.sku.pricePaise, gstRateBp: l.sku.gstRateBp)],
      discountBp: bp,
    );
  }

  void _add(Sku s) {
    setState(() {
      final i = _cart.indexWhere((l) => l.sku.id == s.id);
      if (i >= 0) {
        _cart[i].qtyMilli += 1000;
      } else {
        _cart.add(CartLine(s, 1000));
      }
    });
  }

  Future<void> _editQty(CartLine l) async {
    final c = TextEditingController(text: formatQty(l.qtyMilli));
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Quantity (${l.sku.unit})'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final q = parseQtyMilli(c.text);
              if (q != null) Navigator.pop(ctx, q);
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (v != null) setState(() => l.qtyMilli = v);
  }

  Future<void> _save() async {
    final totals = _totals;
    if (totals == null) return;
    setState(() => _saving = true);
    try {
      final now = DateTime.now();
      final number = await finalizeInvoice(
        widget.db,
        deviceId: widget.ctx.deviceId,
        employeeId: widget.ctx.employeeId,
        items: [for (final l in _cart) SaleItem(l.sku.id, l.qtyMilli)],
        payments: [PaymentIn(_method, totals.grandTotal)],
        discountBp: _discountBp,
        now: now,
      );
      final receipt = ReceiptData(
        shopName: 'PRAHLAD STORES',
        address: 'Begunia More, Barakar, West Bengal',
        invoiceNo: number,
        dateTime: now.toIso8601String().substring(0, 16).replaceFirst('T', ' '),
        lines: [
          for (var i = 0; i < _cart.length; i++)
            ReceiptLine(_cart[i].sku.name, _cart[i].sku.unit, _cart[i].qtyMilli, _cart[i].sku.pricePaise,
                totals.lines[i].taxable),
        ],
        taxable: totals.taxable,
        cgst: totals.cgst,
        sgst: totals.sgst,
        igst: totals.igst,
        roundOff: totals.roundOff,
        grandTotal: totals.grandTotal,
      );
      if (!mounted) return;
      setState(() {
        _cart.clear();
        _discount.text = '0';
      });
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Saved $number'),
          content: SingleChildScrollView(
            child: Text(receiptLines(receipt).join('\n'), style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      );
    } on BillingException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _totals;
    return Scaffold(
      appBar: AppBar(title: const Text('PRAHLAD STORES - New bill')),
      body: Row(
        children: [
          Expanded(
            flex: 5,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    controller: _search,
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search product'),
                    onChanged: _runSearch,
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final s in _results)
                        ListTile(
                          title: Text(s.name),
                          subtitle: Text('GST ${s.gstRateBp / 100}%  per ${s.unit}'),
                          trailing: Text(formatMoney(s.pricePaise)),
                          onTap: () => _add(s),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            flex: 6,
            child: Column(
              children: [
                Expanded(
                  child: _cart.isEmpty
                      ? const Center(child: Text('Tap a product to add it'))
                      : ListView(
                          children: [
                            for (final l in _cart)
                              ListTile(
                                title: Text(l.sku.name),
                                subtitle: Text('${formatQty(l.qtyMilli)} ${l.sku.unit} x ${formatMoney(l.sku.pricePaise)}'),
                                onTap: () => _editQty(l),
                                trailing: IconButton(
                                  icon: const Icon(Icons.close),
                                  onPressed: () => setState(() => _cart.remove(l)),
                                ),
                              ),
                          ],
                        ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: _discount,
                              decoration: const InputDecoration(labelText: 'Discount %'),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          const SizedBox(width: 16),
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(value: 'CASH', label: Text('Cash')),
                              ButtonSegment(value: 'UPI', label: Text('UPI')),
                              ButtonSegment(value: 'CREDIT', label: Text('Credit')),
                            ],
                            selected: {_method},
                            onSelectionChanged: (s) => setState(() => _method = s.first),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (t != null) ...[
                        _row('Taxable', t.taxable),
                        _row('CGST', t.cgst),
                        _row('SGST', t.sgst),
                        _row('Round off', t.roundOff),
                        _row('TOTAL', t.grandTotal, bold: true),
                      ],
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: (t == null || _saving) ? null : _save,
                        child: const Padding(padding: EdgeInsets.all(12), child: Text('Save bill')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, int paise, {bool bold = false}) {
    final style = TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal, fontSize: bold ? 18 : 14);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [Text(label, style: style), Text(formatMoney(paise), style: style)],
    );
  }
}
