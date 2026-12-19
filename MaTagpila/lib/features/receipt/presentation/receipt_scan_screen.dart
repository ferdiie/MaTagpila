// lib/features/receipt/presentation/receipt_scan_screen.dart
//
// Owner-only. Photograph a supplier receipt, read the costs off it, and work
// out what each matched product's selling price should become.
//
// The rule is "keep the same peso profit": if a product earned ₱10 a piece
// before, it still earns ₱10 after the supplier moves their price. Nothing is
// written until the owner reviews and confirms — OCR on a crumpled receipt is
// never certain enough to trust blindly.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/theme/app_theme.dart';
import '../../shared/presentation/widgets/feedback_widgets.dart';
import '../../shared/services/firestore_services.dart';
import '../data/ocr/receipt_ocr.dart';
import '../data/receipt_matcher.dart';
import '../data/receipt_parser.dart';
import '../data/receipt_price_service.dart';
import '../models/price_suggestion.dart';
import '../models/receipt_line.dart';
import 'providers/receipt_providers.dart';

enum _Stage { start, working, review }

/// A review row: the suggestion plus the owner's edits to it.
class _ReviewItem {
  final PriceSuggestion suggestion;
  bool selected;

  /// Set when the owner types their own price instead of taking the
  /// suggested one.
  double? overridePrice;

  _ReviewItem(this.suggestion, {required this.selected});

  /// The price that would actually be written, or null for "cost only".
  double? get effectivePrice => overridePrice ?? suggestion.suggestedPrice;

  bool get canApply => suggestion.product != null;

  /// True when applying this row moves the shelf price.
  bool get movesPrice {
    final price = effectivePrice;
    final current = suggestion.currentPrice;
    if (price == null || current == null) return false;
    return (price - current).abs() >= PriceMath.changeEpsilon;
  }
}

class ReceiptScanScreen extends ConsumerStatefulWidget {
  const ReceiptScanScreen({super.key});

  @override
  ConsumerState<ReceiptScanScreen> createState() => _ReceiptScanScreenState();
}

class _ReceiptScanScreenState extends ConsumerState<ReceiptScanScreen> {
  _Stage _stage = _Stage.start;
  String _statusText = '';
  String? _error;

  ParsedReceipt _receipt = ParsedReceipt.empty;
  List<_ReviewItem> _items = const [];
  String _rawOcrText = '';

  // ── step 1: photo → text → suggestions ─────────────────────────────────

  Future<void> _scan(ImageSource source) async {
    setState(() => _error = null);

    if (!ReceiptOcr.isSupported) {
      setState(() => _error = ReceiptOcr.unsupportedReason);
      return;
    }

    final XFile? photo;
    try {
      photo = await ImagePicker().pickImage(
        source: source,
        // Receipt text is small; keep plenty of detail for the recogniser
        // while staying under a size that slows the phone down.
        maxWidth: 2400,
        imageQuality: 95,
      );
    } catch (e) {
      setState(() => _error = 'Could not open the camera: $e');
      return;
    }

    if (photo == null) return; // cancelled

    setState(() {
      _stage = _Stage.working;
      _statusText = 'Reading the receipt…';
    });

    try {
      final text = await const ReceiptOcr().extractText(photo.path);
      if (!mounted) return;

      if (text.trim().isEmpty) {
        setState(() {
          _stage = _Stage.start;
          _error = 'No text could be read from that photo. Lay the receipt '
              'flat, fill the frame with it, and try again in good light.';
        });
        return;
      }

      final receipt = const ReceiptParser().parse(text);
      if (receipt.lines.isEmpty) {
        setState(() {
          _stage = _Stage.start;
          _rawOcrText = text;
          _error = 'The photo was readable, but no priced items were found '
              'on it. Make sure the item lines and their amounts are in '
              'the shot.';
        });
        return;
      }

      setState(() => _statusText = 'Matching against your products…');

      final storeId = ref.read(effectiveStoreIdProvider);
      if (storeId.isEmpty) {
        setState(() {
          _stage = _Stage.start;
          _error = 'Could not work out which store you are signed in to.';
        });
        return;
      }

      final catalog =
          await ref.read(pricesServiceProvider).getPricesForStore(storeId);
      if (!mounted) return;

      final suggestions = const ReceiptMatcher()
          .suggest(lines: receipt.lines, catalog: catalog);

      setState(() {
        _rawOcrText = text;
        _receipt = receipt;
        _items = suggestions
            .map((s) => _ReviewItem(
                  s,
                  // Tick only confident matches that actually change a price.
                  // Everything else needs a deliberate tap.
                  selected: s.isConfident && s.changesPrice,
                ))
            .toList();
        _stage = _Stage.review;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.start;
        _error = 'Could not read that receipt: $e';
      });
    }
  }

  // ── step 2: apply ──────────────────────────────────────────────────────

  Future<void> _apply() async {
    final chosen = _items.where((i) => i.selected && i.canApply).toList();
    if (chosen.isEmpty) {
      _snack('Nothing is ticked to apply.', isError: true);
      return;
    }

    final auth = ref.read(authServiceProvider);
    final storeId = ref.read(effectiveStoreIdProvider);
    if (storeId.isEmpty || auth.currentUserEmail.isEmpty) {
      _snack('You need to be signed in to update prices.', isError: true);
      return;
    }

    final priceMoves = chosen.where((i) => i.movesPrice).length;
    final confirmed = await _confirmApply(chosen.length, priceMoves);
    if (confirmed != true) return;

    setState(() {
      _stage = _Stage.working;
      _statusText = 'Updating ${chosen.length} products…';
    });

    try {
      final changes = chosen.map((item) {
        final s = item.suggestion;
        return ApprovedPriceChange(
          productId: s.product!.id,
          productName: s.product!.name,
          newCost: s.newCost,
          previousCost: s.previousCost,
          // Only send a price when it actually moves; otherwise this row
          // just records the new cost.
          newPrice: item.movesPrice ? item.effectivePrice : null,
          previousPrice: s.currentPrice,
        );
      }).toList();

      final result = await ref.read(receiptPriceServiceProvider).applyChanges(
            storeId: storeId,
            updatedBy: auth.currentUserEmail,
            changes: changes,
            supplier: _receipt.supplier,
            receiptTotal: _receipt.printedTotal,
          );

      if (!mounted) return;
      setState(() {
        _stage = _Stage.start;
        _items = const [];
        _receipt = ParsedReceipt.empty;
        _rawOcrText = '';
      });
      _snack(
        '${result.pricesChanged} price'
        '${result.pricesChanged == 1 ? '' : 's'} updated, '
        '${result.costsRecorded} cost'
        '${result.costsRecorded == 1 ? '' : 's'} recorded.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _stage = _Stage.review);
      _snack('Could not apply the changes: $e', isError: true);
    }
  }

  Future<bool?> _confirmApply(int total, int priceMoves) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        title: Text('Update prices?', style: AppTextStyles.headingMd),
        content: Text(
          priceMoves == 0
              ? 'No selling prices will change. The new supplier costs will '
                  'be recorded for $total product${total == 1 ? '' : 's'}, so '
                  'the next scan can work out the change.'
              : '$priceMoves selling price${priceMoves == 1 ? '' : 's'} will '
                  'change, and costs will be recorded for '
                  '$total product${total == 1 ? '' : 's'}.\n\n'
                  'Shoppers will see the new prices straight away.',
          style: AppTextStyles.bodyMd,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel',
                style: AppTextStyles.labelMd
                    .copyWith(color: AppColors.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.orange,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
            ),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
  }

  // ── editing one row ────────────────────────────────────────────────────

  Future<void> _editPrice(int index) async {
    final item = _items[index];
    final s = item.suggestion;
    final controller = TextEditingController(
      text: (item.effectivePrice ?? s.currentPrice ?? 0).toStringAsFixed(2),
    );

    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        title: Text(s.product?.name ?? s.line.name,
            style: AppTextStyles.headingSm),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Cost on this receipt: ₱${s.newCost.toStringAsFixed(2)}'
              '${s.previousCost != null ? '  (was ₱${s.previousCost!.toStringAsFixed(2)})' : ''}',
              style: AppTextStyles.bodySm,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}')),
              ],
              decoration: InputDecoration(
                labelText: 'Selling price (₱)',
                labelStyle: AppTextStyles.bodyMd,
                filled: true,
                fillColor: AppColors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  borderSide:
                      const BorderSide(color: AppColors.orange, width: 1.5),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel',
                style: AppTextStyles.labelMd
                    .copyWith(color: AppColors.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () {
              final parsed = double.tryParse(controller.text.trim());
              Navigator.pop(ctx, parsed);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.orange,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            child: const Text('Set price'),
          ),
        ],
      ),
    );

    controller.dispose();
    if (value == null || value <= 0) return;

    setState(() {
      _items[index].overridePrice = PriceMath.round2(value);
      _items[index].selected = true;
    });
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.error : AppColors.success,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  // ── build ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isAdmin = ref.watch(isStoreAdminProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.white,
        surfaceTintColor: AppColors.white,
        elevation: 0,
        title: Text('Receipt Scanner', style: AppTextStyles.headingMd),
        iconTheme: const IconThemeData(color: AppColors.textPrimary),
        actions: [
          if (_stage == _Stage.review && _rawOcrText.isNotEmpty)
            IconButton(
              tooltip: 'Show scanned text',
              icon: const Icon(Icons.text_snippet_outlined),
              onPressed: _showRawText,
            ),
        ],
      ),
      body: !isAdmin
          ? const CenteredNotice(
              icon: Icons.lock_outline_rounded,
              title: 'Owners only',
              message: 'Only the store owner can change prices.',
            )
          : !ReceiptOcr.isSupported
              ? CenteredNotice(
                  icon: Icons.phone_iphone_rounded,
                  title: 'Use the phone app',
                  message: ReceiptOcr.unsupportedReason,
                )
              : switch (_stage) {
                  _Stage.working => BusyView(message: _statusText),
                  _Stage.start => _buildStart(),
                  _Stage.review => _buildReview(),
                },
      bottomNavigationBar: _stage == _Stage.review ? _buildBottomBar() : null,
    );
  }

  void _showRawText() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (ctx, controller) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Text read from the photo', style: AppTextStyles.headingMd),
              const SizedBox(height: 4),
              Text(
                'Useful for checking a line the scanner got wrong.',
                style: AppTextStyles.bodySm,
              ),
              const SizedBox(height: 12),
              Expanded(
                child: SingleChildScrollView(
                  controller: controller,
                  child: SelectableText(
                    _rawOcrText,
                    style: AppTextStyles.bodySm.copyWith(
                      fontFamily: 'monospace',
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStart() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_error != null) ...[
            MessageBanner(message: _error!),
            const SizedBox(height: 16),
          ],
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(AppRadius.xl),
              border: Border.all(color: AppColors.border),
              boxShadow: AppShadows.card,
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: const BoxDecoration(
                    color: AppColors.orangeSurface,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.receipt_long_rounded,
                      color: AppColors.orange, size: 34),
                ),
                const SizedBox(height: 18),
                Text('Scan a supplier receipt',
                    style: AppTextStyles.headingMd,
                    textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(
                  'Take a photo of the receipt from the mall or your '
                  'supplier. Ma.Tagpila reads what you paid per item and '
                  'works out the new selling price that keeps your profit '
                  'the same.',
                  style: AppTextStyles.bodyMd,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: () => _scan(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt_rounded, size: 20),
                    label: Text('Take photo',
                        style: AppTextStyles.headingSm
                            .copyWith(color: Colors.white, fontSize: 15)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.orange,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: () => _scan(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined,
                      size: 18, color: AppColors.orange),
                  label: Text('Choose from gallery',
                      style: AppTextStyles.labelMd
                          .copyWith(color: AppColors.orange)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const InfoCard(
            icon: Icons.lightbulb_outline_rounded,
            title: 'For the best reading',
            children: [
              BulletLine('Lay the receipt flat and smooth out the creases.'),
              BulletLine('Shoot straight down in bright, even light.'),
              BulletLine('Fill the frame with the item lines and amounts.'),
              BulletLine('Very long receipts: photograph them in two goes '
                  'and scan each one.'),
            ],
          ),
          const SizedBox(height: 14),
          const InfoCard(
            icon: Icons.calculate_outlined,
            title: 'How the new price is worked out',
            children: [
              Text(
                'Your profit in pesos stays the same.\n\n'
                'If a product cost you ₱40 and you sold it at ₱50, you were '
                'earning ₱10. When the receipt shows the cost went up to '
                '₱48, the suggested price becomes ₱58 — still ₱10 profit.',
                style: TextStyle(height: 1.5),
              ),
              SizedBox(height: 10),
              Text(
                'Products with no cost recorded yet cannot be repriced on '
                'the first scan — there is no profit to keep. That scan '
                'saves the cost as a starting point, and the next one works '
                'out the change.',
                style: TextStyle(fontSize: 12, height: 1.5),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildReview() {
    final matched = _items.where((i) => i.canApply).length;
    final unmatched = _items.length - matched;
    final increases = _items
        .where((i) => i.suggestion.status == SuggestionStatus.increase)
        .length;
    final decreases = _items
        .where((i) => i.suggestion.status == SuggestionStatus.decrease)
        .length;
    final selectedCount = _items.where((i) => i.selected && i.canApply).length;

    return Column(
      children: [
        Container(
          width: double.infinity,
          color: AppColors.white,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.store_outlined,
                      size: 18, color: AppColors.textSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _receipt.supplier ?? 'Receipt',
                      style: AppTextStyles.labelMd,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_receipt.printedTotal != null)
                    Text(
                      'Total ₱${_receipt.printedTotal!.toStringAsFixed(2)}',
                      style: AppTextStyles.bodySm,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StatChip(
                    label: 'to raise',
                    count: increases,
                    color: AppColors.warning,
                  ),
                  StatChip(
                    label: 'to lower',
                    count: decreases,
                    color: AppColors.success,
                  ),
                  StatChip(
                    label: 'not matched',
                    count: unmatched,
                    color: AppColors.textMuted,
                  ),
                ],
              ),
              if (!_receipt.totalsAgree) ...[
                const SizedBox(height: 12),
                MessageBanner.warning(
                  message: 'The lines read add up to '
                      '₱${_receipt.parsedTotal.toStringAsFixed(2)}, but the '
                      'receipt total says '
                      '₱${_receipt.printedTotal!.toStringAsFixed(2)}. Some '
                      'lines may have been misread — check them before '
                      'applying.',
                ),
              ],
              const SizedBox(height: 6),
              Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() {
                      for (final i in _items) {
                        if (i.canApply) i.selected = true;
                      }
                    }),
                    child: Text('Select all',
                        style: AppTextStyles.labelSm
                            .copyWith(color: AppColors.orange)),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      for (final i in _items) {
                        i.selected = false;
                      }
                    }),
                    child: Text('Clear all',
                        style: AppTextStyles.labelSm
                            .copyWith(color: AppColors.textSecondary)),
                  ),
                  const Spacer(),
                  Text('$selectedCount ticked', style: AppTextStyles.bodySm),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            itemCount: _items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, i) => _SuggestionTile(
              item: _items[i],
              onToggle: _items[i].canApply
                  ? (v) => setState(() => _items[i].selected = v)
                  : null,
              onEditPrice: _items[i].canApply ? () => _editPrice(i) : null,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBottomBar() {
    final chosen = _items.where((i) => i.selected && i.canApply).toList();
    final priceMoves = chosen.where((i) => i.movesPrice).length;

    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        12 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: AppColors.white,
        boxShadow: AppShadows.bottomNav,
      ),
      child: SizedBox(
        height: 52,
        child: ElevatedButton(
          onPressed: chosen.isEmpty ? null : _apply,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.orange,
            foregroundColor: Colors.white,
            disabledBackgroundColor: AppColors.border,
            disabledForegroundColor: AppColors.textMuted,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
          child: Text(
            chosen.isEmpty
                ? 'Nothing selected'
                : priceMoves == 0
                    ? 'Record ${chosen.length} cost'
                        '${chosen.length == 1 ? '' : 's'}'
                    : 'Update $priceMoves price'
                        '${priceMoves == 1 ? '' : 's'}',
            style: AppTextStyles.headingSm
                .copyWith(color: Colors.white, fontSize: 15),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────
//  SUGGESTION TILE
// ─────────────────────────────────────────────
class _SuggestionTile extends StatelessWidget {
  final _ReviewItem item;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onEditPrice;

  const _SuggestionTile({
    required this.item,
    this.onToggle,
    this.onEditPrice,
  });

  @override
  Widget build(BuildContext context) {
    final s = item.suggestion;
    final (Color color, String label) = switch (s.status) {
      SuggestionStatus.increase => (AppColors.warning, 'RAISE'),
      SuggestionStatus.decrease => (AppColors.success, 'LOWER'),
      SuggestionStatus.unchanged => (AppColors.textMuted, 'NO CHANGE'),
      SuggestionStatus.baseline => (AppColors.info, 'FIRST COST'),
      SuggestionStatus.unmatched => (AppColors.error, 'NO MATCH'),
    };

    return Opacity(
      opacity: item.canApply ? 1 : 0.7,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: item.selected
                ? AppColors.orange.withValues(alpha: 0.45)
                : AppColors.border,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 34,
              child: onToggle == null
                  ? const SizedBox(height: 24)
                  : Checkbox(
                      value: item.selected,
                      activeColor: AppColors.orange,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onChanged: (v) => onToggle!(v ?? false),
                    ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.product?.name ?? s.line.name,
                          style: AppTextStyles.headingSm,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(label: label, color: color),
                    ],
                  ),
                  const SizedBox(height: 3),

                  // What the receipt said, so a bad OCR read is visible.
                  Text(
                    'Receipt: "${s.line.name}"'
                    '${s.line.quantity > 1 ? ' ×${s.line.quantity}' : ''}'
                    ' · ₱${s.line.lineAmount.toStringAsFixed(2)}',
                    style: AppTextStyles.bodySm,
                  ),

                  if (s.product != null) ...[
                    const SizedBox(height: 6),
                    _CostRow(suggestion: s),
                    const SizedBox(height: 4),
                    _PriceRow(item: item, onEditPrice: onEditPrice),
                    if (s.matchScore < PriceMath.confidentMatchScore) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Name match is only ${s.matchScore}% — check this is '
                        'the right product.',
                        style: AppTextStyles.bodySm
                            .copyWith(color: AppColors.warning),
                      ),
                    ],
                    if (s.status == SuggestionStatus.baseline) ...[
                      const SizedBox(height: 4),
                      Text(
                        'No cost on record, so the price is left alone. '
                        'Tap the price to set one yourself.',
                        style:
                            AppTextStyles.bodySm.copyWith(color: AppColors.info),
                      ),
                    ],
                    if (item.movesPrice && _wouldSellAtLoss(item)) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Warning: that price is at or below what you paid.',
                        style: AppTextStyles.bodySm
                            .copyWith(color: AppColors.error),
                      ),
                    ],
                  ] else ...[
                    const SizedBox(height: 6),
                    Text(
                      'No product in your catalog looks like this. Add it '
                      'from Add Item, then scan again.',
                      style: AppTextStyles.bodySm
                          .copyWith(color: AppColors.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static bool _wouldSellAtLoss(_ReviewItem item) {
    final price = item.effectivePrice;
    if (price == null) return false;
    return price <= item.suggestion.newCost;
  }
}

class _CostRow extends StatelessWidget {
  final PriceSuggestion suggestion;
  const _CostRow({required this.suggestion});

  @override
  Widget build(BuildContext context) {
    final previous = suggestion.previousCost;
    final delta = suggestion.costDelta;

    return Row(
      children: [
        Text('Cost ', style: AppTextStyles.bodySm),
        if (previous != null) ...[
          Text(
            '₱${previous.toStringAsFixed(2)}',
            style: AppTextStyles.bodySm
                .copyWith(decoration: TextDecoration.lineThrough),
          ),
          const Text('  →  ', style: TextStyle(fontSize: 11)),
        ],
        Text(
          '₱${suggestion.newCost.toStringAsFixed(2)}',
          style: AppTextStyles.labelSm.copyWith(color: AppColors.textPrimary),
        ),
        if (delta != null && delta.abs() >= 0.01) ...[
          const SizedBox(width: 6),
          Text(
            '${delta > 0 ? '+' : '−'}₱${delta.abs().toStringAsFixed(2)}',
            style: AppTextStyles.labelSm.copyWith(
              color: delta > 0 ? AppColors.error : AppColors.success,
            ),
          ),
        ],
      ],
    );
  }
}

class _PriceRow extends StatelessWidget {
  final _ReviewItem item;
  final VoidCallback? onEditPrice;

  const _PriceRow({required this.item, this.onEditPrice});

  @override
  Widget build(BuildContext context) {
    final s = item.suggestion;
    final current = s.currentPrice;
    final next = item.effectivePrice;

    return InkWell(
      onTap: onEditPrice,
      borderRadius: BorderRadius.circular(AppRadius.xs),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Text('Price ', style: AppTextStyles.bodySm),
            if (current != null)
              Text(
                '₱${current.toStringAsFixed(2)}',
                style: AppTextStyles.bodySm.copyWith(
                  decoration: item.movesPrice
                      ? TextDecoration.lineThrough
                      : TextDecoration.none,
                ),
              ),
            if (item.movesPrice && next != null) ...[
              const Text('  →  ', style: TextStyle(fontSize: 11)),
              Text(
                '₱${next.toStringAsFixed(2)}',
                style: AppTextStyles.labelSm.copyWith(
                  color: AppColors.orange,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            if (item.overridePrice != null) ...[
              const SizedBox(width: 6),
              Text('(yours)',
                  style: AppTextStyles.labelSm
                      .copyWith(color: AppColors.textMuted)),
            ],
            if (onEditPrice != null) ...[
              const SizedBox(width: 6),
              const Icon(Icons.edit_outlined,
                  size: 13, color: AppColors.textMuted),
            ],
          ],
        ),
      ),
    );
  }
}
