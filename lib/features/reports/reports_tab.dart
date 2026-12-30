// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../db/app_database.dart';
import '../../domain/money.dart';
import '../../domain/query_helpers.dart';
import '../../providers/app_providers.dart';
import '../shared/app_spacing.dart';

typedef _DailySummaryView = ({
  int billCount,
  int totalSalesPaise,
  int cashCollectedPaise,
  int upiCollectedPaise,
  int bankCollectedPaise,
  int otherCollectedPaise,
  int totalCollectedPaise,
  int newUdhaarPaise,
});

class ReportsTab extends ConsumerStatefulWidget {
  const ReportsTab({super.key});

  @override
  ConsumerState<ReportsTab> createState() => _ReportsTabState();
}

class _ReportsTabState extends ConsumerState<ReportsTab> {
  late DateTime _selectedDate;
  AppDatabase? _db;
  DateTime? _streamDate;
  Stream<_DailySummaryView>? _summaryStream;

  @override
  void initState() {
    super.initState();
    final now = DateTime.fromMillisecondsSinceEpoch(
      ref.read(nowEpochProvider)() * 1000,
    );
    _selectedDate = DateTime(now.year, now.month, now.day);
  }

  void _ensureStream(AppDatabase db) {
    if (identical(_db, db) && _streamDate == _selectedDate) return;
    _db = db;
    _streamDate = _selectedDate;
    final range = localDayEpochRange(_selectedDate);
    _summaryStream = db.dailySummary(range.start, range.end).watchSingle().map(
      (row) => (
        billCount: row.billCount,
        totalSalesPaise: row.totalSalesPaise,
        cashCollectedPaise: row.cashCollectedPaise,
        upiCollectedPaise: row.upiCollectedPaise,
        bankCollectedPaise: row.bankCollectedPaise,
        otherCollectedPaise: row.otherCollectedPaise,
        totalCollectedPaise: row.totalCollectedPaise,
        newUdhaarPaise: row.newUdhaarPaise,
      ),
    );
  }

  void _shiftDay(int delta) {
    setState(() {
      _selectedDate = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day + delta,
      );
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.fromMillisecondsSinceEpoch(
      ref.read(nowEpochProvider)() * 1000,
    );
    final firstDate = DateTime(2020);
    final lastDate = DateTime(now.year + 1, 12, 31);
    final initialDate = _selectedDate.isBefore(firstDate)
        ? firstDate
        : (_selectedDate.isAfter(lastDate) ? lastDate : _selectedDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (!mounted || picked == null) return;
    setState(() {
      _selectedDate = DateTime(picked.year, picked.month, picked.day);
    });
  }

  Widget _metricCard(
    BuildContext context, {
    required String label,
    required String value,
    Color? valueColor,
  }) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.field),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.compact,
          children: [
            Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Text(
              value,
              style: theme.textTheme.headlineSmall?.copyWith(color: valueColor),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeRow(BuildContext context, String label, int paise) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
        Text(formatRupees(paise), style: theme.textTheme.titleMedium),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(appDatabaseProvider);
    _ensureStream(db);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dateLabel = DateFormat('EEE, d MMM yyyy', 'en_US').format(
      _selectedDate,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.field),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous day',
                onPressed: () => _shiftDay(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(dateLabel, overflow: TextOverflow.ellipsis),
                ),
              ),
              IconButton(
                tooltip: 'Next day',
                onPressed: () => _shiftDay(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.field),
          StreamBuilder<_DailySummaryView>(
            stream: _summaryStream,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: () => setState(() {
                      _db = null;
                      _ensureStream(db);
                    }),
                    child: const Text('Could not load report. Retry'),
                  ),
                );
              }
              final summary = snapshot.data;
              if (summary == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.field,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpacing.compact,
                    children: [
                      Expanded(
                        child: _metricCard(
                          context,
                          label: 'Total sales',
                          value: formatRupees(summary.totalSalesPaise),
                        ),
                      ),
                      Expanded(
                        child: _metricCard(
                          context,
                          label: 'Bills',
                          value: '${summary.billCount}',
                        ),
                      ),
                    ],
                  ),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.field),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: AppSpacing.compact,
                        children: [
                          Text(
                            'Collected',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            formatRupees(summary.totalCollectedPaise),
                            style: theme.textTheme.headlineSmall,
                          ),
                          const Divider(),
                          _modeRow(context, 'Cash', summary.cashCollectedPaise),
                          _modeRow(context, 'UPI', summary.upiCollectedPaise),
                          _modeRow(context, 'Bank', summary.bankCollectedPaise),
                          _modeRow(context, 'Other', summary.otherCollectedPaise),
                        ],
                      ),
                    ),
                  ),
                  _metricCard(
                    context,
                    label: 'New udhaar',
                    value: formatRupees(summary.newUdhaarPaise),
                    valueColor: summary.newUdhaarPaise > 0
                        ? colors.error
                        : null,
                  ),
                  Text(
                    'Sales and Collected differ: collected includes old udhaar recovered today.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
