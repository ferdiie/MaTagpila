// lib/features/import/presentation/bulk_import_screen.dart
//
// Owner-only. Reads an Excel/CSV file of products, shows exactly what each
// row would do to the catalog, and writes only the rows the owner ticks.

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../utils/file_save_helper.dart';
import '../../shared/models/price_item_model.dart';
import '../../shared/services/firestore_services.dart';
import '../data/product_import_service.dart';
import '../data/spreadsheet_parser.dart';
import '../../shared/presentation/widgets/feedback_widgets.dart';
import '../models/import_row.dart';
import 'providers/import_providers.dart';

enum _Stage { pickFile, preview, working }

class BulkImportScreen extends ConsumerStatefulWidget {
  const BulkImportScreen({super.key});

  @override
  ConsumerState<BulkImportScreen> createState() => _BulkImportScreenState();
}

class _BulkImportScreenState extends ConsumerState<BulkImportScreen> {
  _Stage _stage = _Stage.pickFile;
  String? _filename;
  String? _error;
  List<ImportRow> _rows = const [];
  Map<String, String> _detectedColumns = const {};
  String _statusText = '';

  // ── step 1: choose and parse a file ────────────────────────────────────

  Future<void> _pickFile() async {
    setState(() => _error = null);

    final FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx', 'xls', 'csv'],
        // Required on web, and avoids a second disk read on mobile.
        withData: true,
      );
    } catch (e) {
      setState(() => _error = 'Could not open the file picker: $e');
      return;
    }

    if (picked == null || picked.files.isEmpty) return; // cancelled

    final file = picked.files.single;
    final bytes = file.bytes;
    if (bytes == null) {
      setState(() => _error = 'Could not read that file. Try another copy.');
      return;
    }

    setState(() {
      _stage = _Stage.working;
      _statusText = 'Reading ${file.name}…';
      _filename = file.name;
    });

    final parsed = const SpreadsheetParser()
        .parse(bytes: Uint8List.fromList(bytes), filename: file.name);

    if (parsed.fatalError != null) {
      setState(() {
        _stage = _Stage.pickFile;
        _error = parsed.fatalError;
      });
      return;
    }

    // Reconcile against the live catalog so the preview can say
    // "new" vs "₱48 → ₱52" per row.
    setState(() => _statusText = 'Comparing with your catalog…');

    final storeId = ref.read(effectiveStoreIdProvider);
    if (storeId.isEmpty) {
      setState(() {
        _stage = _Stage.pickFile;
        _error = 'Could not work out which store you are signed in to. '
            'Try signing out and back in.';
      });
      return;
    }

    List<PriceItem> catalog;
    try {
      catalog = await ref.read(pricesServiceProvider).getPricesForStore(storeId);
    } catch (e) {
      setState(() {
        _stage = _Stage.pickFile;
        _error = 'Could not load your current products: $e';
      });
      return;
    }

    final reconciled = ProductImportService.reconcile(
      rows: parsed.rows,
      catalog: catalog,
    );

    if (!mounted) return;
    setState(() {
      _rows = reconciled;
      _detectedColumns = parsed.detectedColumns;
      _stage = _Stage.preview;
    });
  }

  Future<void> _downloadTemplate() async {
    try {
      final bytes = ProductImportService.buildTemplate();
      final path = await FileSaveHelper.save(
        bytes,
        'matagpila_product_template.xlsx',
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      if (!mounted) return;
      _snack(
        path == null || kIsWeb
            ? 'Template downloaded.'
            : 'Template saved to $path',
      );
      if (path != null && !kIsWeb) await FileSaveHelper.open(path);
    } catch (e) {
      if (mounted) _snack('Could not create the template: $e', isError: true);
    }
  }

  // ── step 2: apply ──────────────────────────────────────────────────────

  Future<void> _commit() async {
    final selected = _rows.where((r) => r.selected && r.isApplicable).toList();
    if (selected.isEmpty) {
      _snack('Nothing is ticked to import.', isError: true);
      return;
    }

    final auth = ref.read(authServiceProvider);
    final storeId = ref.read(effectiveStoreIdProvider);
    if (storeId.isEmpty || auth.currentUserEmail.isEmpty) {
      _snack('You need to be signed in to import.', isError: true);
      return;
    }

    final confirmed = await _confirmImport(selected);
    if (confirmed != true) return;

    setState(() {
      _stage = _Stage.working;
      _statusText = 'Importing ${selected.length} products…';
    });

    try {
      final storeName =
          await ref.read(userStoreNameProvider.future).catchError((_) => '');

      final result = await ref.read(productImportServiceProvider).commit(
            rows: _rows,
            storeId: storeId,
            storeName: storeName,
            addedBy: auth.currentUserEmail,
          );

      if (!mounted) return;
      setState(() {
        _stage = _Stage.pickFile;
        _rows = const [];
        _filename = null;
        _detectedColumns = const {};
      });
      _snack('Imported — ${result.created} added, ${result.updated} updated.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _stage = _Stage.preview);
      _snack('Import failed: $e', isError: true);
    }
  }

  Future<bool?> _confirmImport(List<ImportRow> selected) {
    final creates =
        selected.where((r) => r.status == ImportStatus.newProduct).length;
    final updates =
        selected.where((r) => r.status == ImportStatus.update).length;

    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        title: Text('Import products?', style: AppTextStyles.headingMd),
        content: Text(
          [
            if (creates > 0) '$creates new product${creates == 1 ? '' : 's'} '
                'will be added.',
            if (updates > 0) '$updates existing product'
                '${updates == 1 ? '' : 's'} will have '
                '${updates == 1 ? 'its' : 'their'} price updated.',
            '\nThis cannot be undone automatically.',
          ].join('\n'),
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
            child: const Text('Import'),
          ),
        ],
      ),
    );
  }

  // ── helpers ────────────────────────────────────────────────────────────

  void _setAllSelected(bool value) {
    setState(() {
      _rows = _rows
          .map((r) => r.isApplicable ? r.copyWith(selected: value) : r)
          .toList();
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
        title: Text('Bulk Import', style: AppTextStyles.headingMd),
        iconTheme: const IconThemeData(color: AppColors.textPrimary),
      ),
      body: !isAdmin
          ? const CenteredNotice(
              icon: Icons.lock_outline_rounded,
              title: 'Owners only',
              message: 'Only the store owner can import products.',
            )
          : switch (_stage) {
              _Stage.working => BusyView(message: _statusText),
              _Stage.pickFile => _buildPicker(),
              _Stage.preview => _buildPreview(),
            },
      bottomNavigationBar:
          _stage == _Stage.preview ? _buildBottomBar() : null,
    );
  }

  Widget _buildPicker() {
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
            padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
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
                  child: const Icon(Icons.upload_file_rounded,
                      color: AppColors.orange, size: 34),
                ),
                const SizedBox(height: 18),
                Text('Import products from a file',
                    style: AppTextStyles.headingMd,
                    textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(
                  'Add or update many products at once from an Excel (.xlsx) '
                  'or CSV file. You will see exactly what changes before '
                  'anything is saved.',
                  style: AppTextStyles.bodyMd,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _pickFile,
                    icon: const Icon(Icons.folder_open_rounded, size: 20),
                    label: Text('Choose file',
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
                  onPressed: _downloadTemplate,
                  icon: const Icon(Icons.download_rounded,
                      size: 18, color: AppColors.orange),
                  label: Text(
                    'Download blank template',
                    style:
                        AppTextStyles.labelMd.copyWith(color: AppColors.orange),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          InfoCard(
            icon: Icons.table_chart_outlined,
            title: 'What your file needs',
            children: [
              const BulletLine('A Name column — also accepts Product, Item '
                  'or Description.'),
              const BulletLine('A Price column — also accepts Selling Price or SRP.'),
              const BulletLine('Optional: Cost, Unit, Category, Barcode.'),
              const BulletLine('Columns can be in any order. Headings do not have to '
                  'be on the first row.'),
              const SizedBox(height: 8),
              Text(
                'Adding a Cost column is worth it — the receipt scanner uses '
                'it to work out how much a price should move when your '
                'supplier changes theirs.',
                style: AppTextStyles.bodySm,
              ),
            ],
          ),
        ],
      ),
    );
  }


  Widget _buildPreview() {
    final summary = ProductImportService.summarise(_rows);
    final selectedCount =
        _rows.where((r) => r.selected && r.isApplicable).length;

    return Column(
      children: [
        Container(
          width: double.infinity,
          color: AppColors.white,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.description_outlined,
                      size: 18, color: AppColors.textSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _filename ?? 'Selected file',
                      style: AppTextStyles.labelMd,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _stage = _Stage.pickFile;
                      _rows = const [];
                    }),
                    child: Text('Change',
                        style: AppTextStyles.labelSm
                            .copyWith(color: AppColors.orange)),
                  ),
                ],
              ),
              if (_detectedColumns.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Read as: ${_detectedColumns.entries.map(
                          (e) => '${e.value} → ${e.key}',
                        ).join(' · ')}',
                    style: AppTextStyles.bodySm,
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StatChip(
                    label: 'New',
                    count: summary.toCreate,
                    color: AppColors.success,
                  ),
                  StatChip(
                    label: 'Update',
                    count: summary.toUpdate,
                    color: AppColors.info,
                  ),
                  StatChip(
                    label: 'No change',
                    count: summary.unchanged,
                    color: AppColors.textMuted,
                  ),
                  StatChip(
                    label: 'Errors',
                    count: summary.errors,
                    color: AppColors.error,
                  ),
                ],
              ),
              if (summary.selectable > 0) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => _setAllSelected(true),
                      child: Text('Select all',
                          style: AppTextStyles.labelSm
                              .copyWith(color: AppColors.orange)),
                    ),
                    TextButton(
                      onPressed: () => _setAllSelected(false),
                      child: Text('Clear all',
                          style: AppTextStyles.labelSm
                              .copyWith(color: AppColors.textSecondary)),
                    ),
                    const Spacer(),
                    Text('$selectedCount ticked', style: AppTextStyles.bodySm),
                  ],
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            itemCount: _rows.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, i) {
              final row = _rows[i];
              return _ImportRowTile(
                row: row,
                onToggle: row.isApplicable
                    ? (value) => setState(() {
                          final next = [..._rows];
                          next[i] = row.copyWith(selected: value);
                          _rows = next;
                        })
                    : null,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBottomBar() {
    final selectedCount =
        _rows.where((r) => r.selected && r.isApplicable).length;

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
          onPressed: selectedCount == 0 ? null : _commit,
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
            selectedCount == 0
                ? 'Nothing selected'
                : 'Import $selectedCount product${selectedCount == 1 ? '' : 's'}',
            style: AppTextStyles.headingSm
                .copyWith(color: Colors.white, fontSize: 15),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────
//  ROW TILE
// ─────────────────────────────────────────────
class _ImportRowTile extends StatelessWidget {
  final ImportRow row;
  final ValueChanged<bool>? onToggle;

  const _ImportRowTile({required this.row, this.onToggle});

  @override
  Widget build(BuildContext context) {
    final (Color color, String label) = switch (row.status) {
      ImportStatus.newProduct => (AppColors.success, 'NEW'),
      ImportStatus.update => (AppColors.info, 'UPDATE'),
      ImportStatus.unchanged => (AppColors.textMuted, 'NO CHANGE'),
      ImportStatus.error => (AppColors.error, 'ERROR'),
    };

    return Opacity(
      opacity: row.isApplicable ? 1 : 0.65,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: row.status == ImportStatus.error
                ? AppColors.error.withValues(alpha: 0.35)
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
                      value: row.selected,
                      activeColor: AppColors.orange,
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize:
                          MaterialTapTargetSize.shrinkWrap,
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
                          row.name.isEmpty ? '(no name)' : row.name,
                          style: AppTextStyles.headingSm,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(label: label, color: color),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Row ${row.rowNumber}'
                    '${row.price != null ? ' · ₱${row.price!.toStringAsFixed(2)}' : ''}'
                    '${row.cost != null ? ' · cost ₱${row.cost!.toStringAsFixed(2)}' : ''}'
                    '${row.unit != null ? ' · ${row.unit}' : ''}'
                    '${row.category != null ? ' · ${row.category}' : ''}',
                    style: AppTextStyles.bodySm,
                  ),
                  if (row.message != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      row.message!,
                      style: AppTextStyles.bodySm.copyWith(
                        color: row.status == ImportStatus.error
                            ? AppColors.error
                            : AppColors.textSecondary,
                        fontWeight: row.status == ImportStatus.error
                            ? FontWeight.w500
                            : FontWeight.w400,
                      ),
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
}

// ─────────────────────────────────────────────
