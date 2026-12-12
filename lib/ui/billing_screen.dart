// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../core/qty.dart';
import '../core/tax.dart';
import '../data/billing_repo.dart';
import '../data/catalog_repo.dart';
import '../data/demo_seed.dart';
import '../printing/receipt.dart';

const brandBlue = Color(0xFF0B3D91);
const brandAmber = Color(0xFFFFB300);

class CartLine {
  final Sku sku;
  int qtyMilli;
  int ratePaise;
  CartLine(this.sku, this.qtyMilli) : ratePaise = sku.pricePaise;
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
  List<Category> _categories = [];
  String? _primary;
  String? _secondary;
  final List<CartLine> _cart = [];
  String _method = 'CASH';
  bool _saving = false;
  bool _inclusive = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final cats = await loadCategories(widget.db);
    final incl = await priceIncludesGst(widget.db);
    if (!mounted) return;
    setState(() {
      _categories = cats;
      _inclusive = incl;
    });
    await _runSearch();
  }

  @override
  void dispose() {
    _search.dispose();
    _discount.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final r = await searchSkus(widget.db, _search.text, categoryId: _secondary ?? _primary);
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
      [for (final l in _cart) LineIn(qtyMilli: l.qtyMilli, ratePaise: l.ratePaise, gstRateBp: l.sku.gstRateBp)],
      discountBp: bp,
      taxInclusive: _inclusive,
    );
  }

  /// The same rule the database layer enforces: price cut and bill discount together
  /// may not go beyond this employee's limit.
  bool _belowLimit(CartLine l) =>
      l.ratePaise * (10000 - _discountBp) < l.sku.pricePaise * (10000 - widget.ctx.maxDiscountBp);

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

  Future<void> _editPrice(CartLine l) async {
    final c = TextEditingController(text: formatMoney(l.ratePaise));
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Price per ${l.sku.unit}'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final p = parseMoneyPaise(c.text);
              if (p != null) Navigator.pop(ctx, p);
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (v != null) setState(() => l.ratePaise = v);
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
        items: [for (final l in _cart) SaleItem(l.sku.id, l.qtyMilli, ratePaise: l.ratePaise)],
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
            ReceiptLine(_cart[i].sku.name, _cart[i].sku.unit, _cart[i].qtyMilli, _cart[i].ratePaise,
                totals.lines[i].gross),
        ],
        discountPaise: totals.lines.fold<int>(0, (a, l) => a + l.discount),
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

  List<Category> get _primaries => _categories.where((c) => c.parentId == null).toList();
  List<Category> get _secondaries =>
      _primary == null ? [] : _categories.where((c) => c.parentId == _primary).toList();

  Widget _chips(List<Category> cats, String? selected, void Function(String?) onPick, {required String allLabel}) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(label: Text(allLabel), selected: selected == null, onSelected: (_) => onPick(null)),
          ),
          for (final c in cats)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text(c.name), selected: selected == c.id, onSelected: (_) => onPick(c.id)),
            ),
        ],
      ),
    );
  }

  Widget _stepper({
    required String label,
    required String value,
    required VoidCallback? onMinus,
    required VoidCallback onPlus,
    required VoidCallback onTap,
    bool warn = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton.filledTonal(onPressed: onMinus, icon: const Icon(Icons.remove)),
            InkWell(
              onTap: onTap,
              child: Container(
                constraints: const BoxConstraints(minWidth: 72),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                alignment: Alignment.center,
                child: Text(value,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: warn ? Colors.red : brandBlue)),
              ),
            ),
            IconButton.filled(onPressed: onPlus, icon: const Icon(Icons.add)),
          ],
        ),
      ],
    );
  }

  Widget _cartCard(CartLine l) {
    final warn = _belowLimit(l);
    final amount = (l.qtyMilli * l.ratePaise + 500) ~/ 1000;
    return Card(
      color: Colors.white,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(l.sku.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                Text(formatMoney(amount), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _cart.remove(l))),
              ],
            ),
            Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                _stepper(
                  label: 'Quantity (${l.sku.unit})',
                  value: formatQty(l.qtyMilli),
                  onMinus: l.qtyMilli > 1000 ? () => setState(() => l.qtyMilli -= 1000) : null,
                  onPlus: () => setState(() => l.qtyMilli += 1000),
                  onTap: () => _editQty(l),
                ),
                _stepper(
                  label: 'Price per ${l.sku.unit}',
                  value: formatMoney(l.ratePaise),
                  warn: warn,
                  onMinus: l.ratePaise >= 100 ? () => setState(() => l.ratePaise -= 100) : null,
                  onPlus: () => setState(() => l.ratePaise += 100),
                  onTap: () => _editPrice(l),
                ),
              ],
            ),
            if (warn)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Price is below your allowed discount limit',
                    style: TextStyle(color: Colors.red, fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _totals;
    final blocked = _cart.any(_belowLimit);
    final discountPaise = t == null ? 0 : t.lines.fold<int>(0, (a, l) => a + l.discount);
    final subtotal = t == null ? 0 : t.lines.fold<int>(0, (a, l) => a + l.gross);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 80,
        titleSpacing: 16,
        shape: const Border(bottom: BorderSide(color: brandAmber, width: 4)),
        title: Row(
          children: [
            Image.asset('assets/logo.png', height: 64),
            const SizedBox(width: 20),
            const Text('New bill', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
      body: Row(
        children: [
          Expanded(
            flex: 5,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  child: TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Search product',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                    ),
                    onChanged: (_) => _runSearch(),
                  ),
                ),
                _chips(_primaries, _primary, (id) {
                  setState(() {
                    _primary = id;
                    _secondary = null;
                  });
                  _runSearch();
                }, allLabel: 'All'),
                if (_secondaries.isNotEmpty)
                  _chips(_secondaries, _secondary, (id) {
                    setState(() => _secondary = id);
                    _runSearch();
                  }, allLabel: 'All ${_categories.firstWhere((c) => c.id == _primary).name}'),
                Expanded(
                  child: _results.isEmpty
                      ? const Center(child: Text('No products found'))
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 12),
                          children: [
                            for (final s in _results)
                              Card(
                                color: Colors.white,
                                margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                                child: ListTile(
                                  title: Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                  subtitle: Text('per ${s.unit}'),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(formatMoney(s.pricePaise),
                                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: brandBlue)),
                                      const SizedBox(width: 12),
                                      const Icon(Icons.add_circle, color: brandAmber, size: 32),
                                    ],
                                  ),
                                  onTap: () => _add(s),
                                ),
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
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Image.asset('assets/logo.png', height: 200),
                              const SizedBox(height: 12),
                              const Text('Tap a product to add it to the bill', style: TextStyle(color: Colors.black54)),
                            ],
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 12),
                          children: [for (final l in _cart) _cartCard(l)],
                        ),
                ),
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(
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
                      for (final m in const [('CASH', 'Cash'), ('UPI', 'UPI'), ('CREDIT', 'Credit')])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(m.$2),
                            selected: _method == m.$1,
                            onSelected: (_) => setState(() => _method = m.$1),
                          ),
                        ),
                    ],
                  ),
                ),
                Container(
                  color: brandBlue,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (t != null && discountPaise > 0) ...[
                        _row('Subtotal', subtotal),
                        _row('Discount', -discountPaise),
                      ],
                      if (t != null && t.roundOff != 0) _row('Round off', t.roundOff),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('TOTAL', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                          Text(formatMoney(t?.grandTotal ?? 0),
                              style: const TextStyle(color: brandAmber, fontSize: 34, fontWeight: FontWeight.bold)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: brandAmber, foregroundColor: Colors.black),
                        onPressed: (t == null || _saving || blocked) ? null : _save,
                        child: const Padding(
                          padding: EdgeInsets.all(14),
                          child: Text('Save bill', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        ),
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

  Widget _row(String label, int paise) {
    const style = TextStyle(color: Colors.white70, fontSize: 14);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [Text(label, style: style), Text(formatMoney(paise), style: style)],
    );
  }
}
