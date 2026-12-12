import 'package:seneb_law/app/settings/appearance_settings.dart';
import 'package:seneb_law/core/validation/input_rules.dart';
import 'package:flutter/material.dart';
import 'package:seneb_law/core/money/money.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:seneb_law/app/theme/app_colors.dart';
import 'package:seneb_law/app/theme/app_widgets.dart';
import '../cubit/treasury_cubit.dart';
import '../cubit/treasury_state.dart';
import 'package:seneb_law/features/shared/presentation/async_save_dialog.dart';
import 'package:seneb_law/features/shared/presentation/legacy_treasury_notice.dart';

class TreasuryScreen extends StatefulWidget {
  const TreasuryScreen({super.key});

  @override
  State<TreasuryScreen> createState() => _TreasuryScreenState();
}

class _TreasuryScreenState extends State<TreasuryScreen> {
  final _titleController = TextEditingController();
  final _amountController = TextEditingController();
  String _selectedType = 'INCOME';

  @override
  void initState() {
    super.initState();
    context.read<TreasuryCubit>().loadTreasuryData();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _showAddTransactionDialog(
    BuildContext context,
    TreasuryCubit cubit,
  ) async {
    final saved = await showAsyncSaveDialog(
      context: context,
      builder: (_) => AsyncSaveDialog(
        title: context.bilingual('إضافة حركة مالية', 'Add transaction'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            StatefulBuilder(
              builder: (context, update) => SegmentedButton<String>(
                segments: [
                  ButtonSegment(
                    value: 'INCOME',
                    label: Text(
                      context.bilingual('إيراد / أتعاب', 'Income or fees'),
                    ),
                  ),
                  ButtonSegment(
                    value: 'EXPENSE',
                    label: Text(context.bilingual('مصروفات', 'Expenses')),
                  ),
                ],
                selected: {_selectedType},
                onSelectionChanged: (value) =>
                    update(() => _selectedType = value.first),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              validator: InputRules.requiredText,
              controller: _titleController,
              decoration: InputDecoration(
                labelText: context.bilingual('البيان', 'Description'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              validator: (v) => InputRules.amount(v),
              controller: _amountController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: context.bilingual('المبلغ (جنيه)', 'Amount (EGP)'),
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        validate: () => null,
        onSave: () => cubit.addTransaction(
          title: _titleController.text.trim(),
          amount: double.parse(
            Money.parse(_amountController.text).toDecimalString(),
          ),
          type: _selectedType,
        ),
      ),
    );
    if (saved == true) {
      _titleController.clear();
      _amountController.clear();
    }
  }

  Widget _buildSummaryCard(
    String title,
    double amount,
    Color color,
    IconData icon,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14.0),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x06000000),
              blurRadius: 4,
              offset: Offset(0, 1),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$amount ج.م',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.bilingual('الخزينة والماليات', 'Treasury and finance'),
        ),
      ),
      body: BlocBuilder<TreasuryCubit, TreasuryState>(
        builder: (context, state) {
          if (state is TreasuryLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state is TreasuryError) {
            return Center(
              child: Text(
                context.bilingual(
                  'خطأ: ${state.message}',
                  'Error: ${state.message}',
                ),
              ),
            );
          }

          if (state is TreasuryLoaded) {
            return Column(
              children: [
                if (!context
                    .read<TreasuryCubit>()
                    .repository
                    .canPostLegacyTransactions)
                  const LegacyTreasuryNotice(),
                // كروت الملخص المالي
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Row(
                    children: [
                      _buildSummaryCard(
                        context.bilingual('إيرادات', 'Income'),
                        state.summary['income']!,
                        Colors.green,
                        Icons.arrow_downward,
                      ),
                      _buildSummaryCard(
                        context.bilingual('مصروفات', 'Expenses'),
                        state.summary['expense']!,
                        Colors.red,
                        Icons.arrow_upward,
                      ),
                      _buildSummaryCard(
                        context.bilingual('الصافي', 'Net'),
                        state.summary['net']!,
                        Theme.of(context).primaryColor,
                        Icons.account_balance_wallet,
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Padding(
                  padding: EdgeInsets.all(8.0),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      context.bilingual(
                        'سجل الحركات المالية',
                        'Transaction history',
                      ),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                // قائمة الحركات
                Expanded(
                  child: state.transactions.isEmpty
                      ? Center(
                          child: Padding(
                            padding: EdgeInsets.all(32),
                            child: AppEmptyState(
                              icon: Icons.account_balance_wallet_outlined,
                              title: context.bilingual(
                                'لا توجد حركات مالية مسجلة',
                                'No transactions recorded',
                              ),
                              subtitle: context.bilingual(
                                'سجّل أول حركة إيراد أو مصروف في الخزينة.',
                                'Record your first income or expense transaction.',
                              ),
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          itemCount: state.transactions.length,
                          itemBuilder: (context, index) {
                            final t = state.transactions[index];
                            final isIncome = t.type == 'INCOME';
                            final color = isIncome
                                ? AppColors.success
                                : AppColors.error;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: color.withValues(alpha: 0.1),
                                  child: Icon(
                                    isIncome
                                        ? Icons.arrow_downward
                                        : Icons.arrow_upward,
                                    color: color,
                                    size: 20,
                                  ),
                                ),
                                title: Text(
                                  t.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  '${t.transactionDate.year}-${t.transactionDate.month}-${t.transactionDate.day}',
                                  style: TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                    fontSize: 13,
                                  ),
                                ),
                                trailing: Text(
                                  '${isIncome ? '+' : '-'}${t.amount} ج.م',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: color,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          }
          return const SizedBox.shrink();
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed:
            !context.read<TreasuryCubit>().repository.canPostLegacyTransactions
            ? null
            : () => _showAddTransactionDialog(
                context,
                context.read<TreasuryCubit>(),
              ),
        icon: const Icon(Icons.add),
        label: Text(context.bilingual('حركة جديدة', 'New transaction')),
      ),
    );
  }
}
