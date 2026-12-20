import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import 'shift_report_page.dart';
import 'shift_variance_approval_dialog.dart';
import '../session/pos_session.dart';
import '../session/shift_recovery_current.dart';
import '../store/pos_holds_store.dart';

class ShiftPage extends StatefulWidget {
  const ShiftPage({
    super.key,
    this.session,
    this.apiOverride,
    this.localStoreOverride,
    this.ownerUserId,
    this.branchId,
    this.deviceId,
  });
  final PosSession? session;
  final M1PosApiClient? apiOverride;
  final PosHoldsStore? localStoreOverride;
  final int? ownerUserId;
  final int? branchId;
  final String? deviceId;

  @override
  State<ShiftPage> createState() => _ShiftPageState();
}

class _ShiftPageState extends State<ShiftPage> {
  final _opening = TextEditingController();
  final _counted = TextEditingController();
  final _openingFocus = FocusNode();
  final _countedFocus = FocusNode();
  // Accepts Arabic-Indic digits and the Arabic decimal separator, stored as ASCII.
  static final _cashInputFormatter = TextInputFormatter.withFunction((
    oldValue,
    newValue,
  ) {
    final text = normalizeCashDigits(newValue.text);
    if (!RegExp(r'^\d*(\.\d*)?$').hasMatch(text)) return oldValue;
    return text == newValue.text ? newValue : newValue.copyWith(text: text);
  });
  final _notes = TextEditingController();
  final _reason = TextEditingController();
  M1PosShift? _shift;
  M1PosShift? _closedOpeningShift;
  Map<String, Object?>? _receipt;
  String? _error;
  bool _openingInvalid = false;
  String? _operationKey;
  String? _approvalProof;
  String? _openGlobalId;
  bool _loading = true;
  bool _busy = false;
  bool _closeForm = false;
  bool _reasonRequired = false;
  bool _ambiguous = false;
  bool _officeOnline = true;
  bool _previousDevice = false;
  int _pending = 0;
  bool get _online =>
      (widget.apiOverride ?? widget.session?.posApi) != null && _officeOnline;
  M1PosApiClient? get _api => widget.apiOverride ?? widget.session?.posApi;
  Future<PosHoldsStore> get _store => widget.localStoreOverride != null
      ? Future.value(widget.localStoreOverride!)
      : widget.session?.holdsStore ?? Future.value(PosHoldsStore.memory());
  int? get _owner => widget.ownerUserId ?? widget.session?.ownerUserId;
  int? get _branch => widget.branchId ?? widget.session?.branchId;
  String? get _device => widget.deviceId ?? _api?.credentials.deviceId;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _opening.dispose();
    _counted.dispose();
    _openingFocus.dispose();
    _countedFocus.dispose();
    _notes.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _cache(M1PosShift shift) async {
    final owner = _owner;
    final branch = _branch;
    final device = _device;
    if (owner == null || branch == null || device == null) return;
    await (await _store).saveShiftSnapshot(
      deviceId: device,
      ownerUserId: owner,
      branchId: branch,
      shift: shift,
    );
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = _api;
    if (api == null) {
      _officeOnline = false;
      if (mounted) {
        setState(() {
          _loading = false;
          _shift = null;
        });
      }
      return;
    }
    try {
      final current = await loadShiftRecoveryCurrent(api);
      _officeOnline = true;
      final shift = current.shift;
      if (shift == null) {
        final owner = _owner;
        final branch = _branch;
        final device = _device;
        if (owner != null && branch != null && device != null) {
          await (await _store).clearShiftSnapshot(
            deviceId: device,
            ownerUserId: owner,
            branchId: branch,
          );
        }
      } else {
        await _cache(shift);
      }
      if (mounted) {
        setState(() {
          _shift = shift;
          _previousDevice = current.previousDevice;
          _loading = false;
          _ambiguous = false;
        });
      }
      if (shift != null) await _restoreCloseIntent(shift);
      await _refreshPending();
    } on M1PosApiError catch (error) {
      _officeOnline = error.kind != ApiErrorKind.network;
      if (error.kind == ApiErrorKind.network) {
        final owner = _owner;
        final branch = _branch;
        final device = _device;
        if (owner != null && branch != null && device != null) {
          final cached = await (await _store).loadShiftSnapshot(
            deviceId: device,
            ownerUserId: owner,
            branchId: branch,
          );
          if (mounted) {
            setState(() {
              _shift =
                  cached == null ||
                      !{
                        'open',
                        'closing',
                        'needs_reconciliation',
                      }.contains(cached.shift.status)
                  ? null
                  : cached.shift;
              _loading = false;
              _error = null;
            });
          }
          final cachedShift = cached?.shift;
          if (cachedShift != null) {
            final owner = _owner;
            final branch = _branch;
            final device = _device;
            if (owner != null && branch != null && device != null) {
              final intent = await (await _store).loadShiftCloseIntent(
                deviceId: device,
                ownerUserId: owner,
                branchId: branch,
                shiftGlobalId: cachedShift.globalId,
              );
              if (intent != null && mounted) {
                _operationKey = intent['idempotencyKey'] as String?;
                _approvalProof = intent['approvalProof'] as String?;
                _counted.text = '${intent['actualCash'] ?? ''}';
                _reason.text = '${intent['reason'] ?? ''}';
                _notes.text = '${intent['notes'] ?? ''}';
                setState(() {
                  _closeForm = true;
                  _ambiguous = true;
                });
              }
            }
          }
          await _refreshPending();
          return;
        }
      }
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.code;
        });
      }
    }
  }

  Future<void> _restoreCloseIntent(M1PosShift shift) async {
    final owner = _owner;
    final branch = _branch;
    final device = _device;
    if (owner == null || branch == null || device == null) return;
    final intent = await (await _store).loadShiftCloseIntent(
      deviceId: device,
      ownerUserId: owner,
      branchId: branch,
      shiftGlobalId: shift.globalId,
    );
    if (intent == null) return;
    _operationKey = intent['idempotencyKey'] as String?;
    _approvalProof = intent['approvalProof'] as String?;
    _counted.text = '${intent['actualCash'] ?? ''}';
    _reason.text = '${intent['reason'] ?? ''}';
    _notes.text = '${intent['notes'] ?? ''}';
    if (mounted) {
      setState(() {
        _closeForm = true;
        _ambiguous = true;
      });
    }
    await _resolveCloseAmbiguity(shift, 'shift_needs_reconciliation');
  }

  Future<void> _refreshPending() async {
    final shift = _shift;
    final owner = _owner;
    final branch = _branch;
    final device = _device;
    if (shift == null || owner == null || branch == null || device == null) {
      return;
    }
    final count = await (await _store).pendingSalesForShift(
      deviceId: device,
      ownerUserId: owner,
      branchId: branch,
      shiftGlobalId: shift.globalId,
    );
    if (mounted) setState(() => _pending = count);
  }

  Future<void> _open() async {
    final api = _api;
    if (api == null || _busy || _previousDevice) return;
    final opening = double.tryParse(normalizeCashDigits(_opening.text.trim()));
    if (opening == null || opening < 0 || !opening.isFinite) {
      // Never silent (defect 361): a silent button reads as a disabled one.
      // Empty is NOT assumed to be 0: the cashier states the drawer cash.
      setState(() => _openingInvalid = true);
      return;
    }
    setState(() {
      _openingInvalid = false;
      _busy = true;
      _error = null;
    });
    _openGlobalId ??= api.newIdempotencyKey();
    _operationKey ??= api.newIdempotencyKey();
    try {
      final result = await api.openShift(
        globalId: _openGlobalId!,
        openingBalance: opening,
        idempotencyKey: _operationKey!,
      );
      await _cache(result.shift);
      if (mounted) {
        setState(() {
          _shift = result.shift;
          _operationKey = null;
          _openGlobalId = null;
        });
      }
      await _refreshPending();
    } on M1PosApiError catch (error) {
      if (mounted) {
        setState(() {
          _error = error.code;
          if (error.code == 'shift_already_open') {
            _previousDevice = true;
            // A terminal rejection is journalled; reuse would replay the 409 after recovery.
            _operationKey = null;
            _openGlobalId = null;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close({bool retry = false}) async {
    final api = _api;
    final shift = _shift;
    final amount = double.tryParse(_counted.text.trim());
    if (api == null || shift == null || amount == null || amount < 0 || _busy) {
      return;
    }
    await _refreshPending();
    if (_pending > 0) {
      setState(() => _error = 'pending_sales');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    _operationKey ??= api.newIdempotencyKey();
    final owner = _owner;
    final branch = _branch;
    final device = _device;
    if (owner != null && branch != null && device != null) {
      await (await _store).saveShiftCloseIntent(
        deviceId: device,
        ownerUserId: owner,
        branchId: branch,
        shiftGlobalId: shift.globalId,
        idempotencyKey: _operationKey!,
        actualCash: amount,
        reason: _reason.text,
        notes: _notes.text,
        approvalProof: _approvalProof,
      );
    }
    var submitApproved = false;
    try {
      final result = await api.closeShift(
        shiftGlobalId: shift.globalId,
        actualCash: amount,
        idempotencyKey: _operationKey!,
        reason: _reason.text,
        notes: _notes.text,
        approvalProof: _approvalProof,
      );
      final fields = result.fields;
      await _cache(result.shift);
      if (owner != null && branch != null && device != null) {
        await (await _store).clearShiftCloseIntent(
          deviceId: device,
          ownerUserId: owner,
          branchId: branch,
          shiftGlobalId: shift.globalId,
        );
      }
      if (mounted) {
        setState(() {
          _receipt = fields;
          _closedOpeningShift = shift;
          _shift = result.shift;
          _closeForm = false;
          _ambiguous = false;
          _operationKey = null;
        });
      }
    } on M1PosApiError catch (error) {
      _officeOnline = error.kind != ApiErrorKind.network;
      if (error.code == 'variance_reason_required') {
        if (owner != null && branch != null && device != null) {
          await (await _store).clearShiftCloseIntent(
            deviceId: device,
            ownerUserId: owner,
            branchId: branch,
            shiftGlobalId: shift.globalId,
          );
        }
        _operationKey = null;
        if (mounted) {
          setState(() {
            _closeForm = true;
            _reasonRequired = true;
            _error = error.code;
          });
        }
      } else if (error.code == 'variance_approval_required') {
        if (owner != null && branch != null && device != null) {
          await (await _store).clearShiftCloseIntent(
            deviceId: device,
            ownerUserId: owner,
            branchId: branch,
            shiftGlobalId: shift.globalId,
          );
        }
        _operationKey = null;
        _approvalProof = null;
        if (mounted) {
          final proof = await showShiftVarianceApproval(context, api);
          if (mounted && proof != null) {
            _approvalProof = proof;
            submitApproved = true;
          }
        }
      } else if (error.kind == ApiErrorKind.network ||
          error.code == 'shift_close_in_progress' ||
          error.code == 'shift_already_closed' ||
          error.code == 'shift_needs_reconciliation') {
        await _resolveCloseAmbiguity(shift, error.code);
      } else if (mounted) {
        setState(() => _error = error.code);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (submitApproved && mounted) await _close();
  }

  Future<void> _resolveCloseAmbiguity(M1PosShift shift, String code) async {
    final api = _api;
    if (api == null) return;
    try {
      final lookup = await api.lookupShift(shift.globalId);
      _officeOnline = true;
      final found = lookup.shift;
      {
        await _cache(found);
        if (found.status == 'closed') {
          final owner = _owner;
          final branch = _branch;
          final device = _device;
          if (owner != null && branch != null && device != null) {
            await (await _store).clearShiftCloseIntent(
              deviceId: device,
              ownerUserId: owner,
              branchId: branch,
              shiftGlobalId: shift.globalId,
            );
          }
          if (mounted) {
            setState(() {
              _closedOpeningShift = shift;
              _shift = found;
              _receipt = {...lookup.fields, ...found.fields};
              _ambiguous = false;
              _closeForm = false;
              _operationKey = null;
            });
          }
          return;
        }
        if (mounted) {
          setState(() {
            _shift = found;
            _ambiguous = true;
            _error = found.status == 'needs_reconciliation'
                ? 'shift_needs_reconciliation'
                : code;
          });
        }
      }
    } on M1PosApiError {
      _officeOnline = false;
      if (mounted) {
        setState(() {
          _ambiguous = true;
          _error = code;
        });
      }
    }
  }

  String _message(Tr t, String code) => switch (code) {
    'network' => t('shiftOfficeRequired'),
    'pending_sales' => t('shiftPendingClose'),
    'variance_reason_required' => t('shiftReasonRequired'),
    'shift_needs_reconciliation' => t('shiftReconciliation'),
    'shift_close_in_progress' => t('shiftClosing'),
    'shift_already_open' => t('shiftAlreadyOpen'),
    'permission_denied' || 'pos_scope_denied' => t('shiftPermission'),
    _ => S.errorText(context, code),
  };

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final shift = _shift;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PicPosPageHeader(
          title: t('navShift'),
          subtitle: t('shiftSub'),
          icon: Icons.point_of_sale,
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(PicPosSpacing.md),
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          _message(t, _error!),
                          key: const Key('shift-message'),
                        ),
                      ),
                    if (!_online) Text(t('shiftOfflineReadOnly')),
                    if (_receipt != null) _receiptView(t, _receipt!),
                    if (_previousDevice && shift == null) ...[
                      if (_error != 'shift_already_open')
                        Text(t('shiftAlreadyOpen')),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _refresh,
                        icon: const Icon(Icons.refresh),
                        label: Text(t('shiftCheckDesktopClose')),
                      ),
                    ] else if (shift == null && _receipt == null) ...[
                      Text(t('shiftNoOpen')),
                      TextField(
                        controller: _opening,
                        focusNode: _openingFocus,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [_cashInputFormatter],
                        decoration: InputDecoration(
                          labelText: t('shiftOpeningCash'),
                          hintText: '0.00',
                          errorText: _openingInvalid
                              ? t('shiftOpeningRequired')
                              : null,
                        ),
                        onChanged: (_) {
                          if (_openingInvalid) {
                            setState(() => _openingInvalid = false);
                          }
                        },
                        onTap: () {
                          if (_opening.text.isNotEmpty) {
                            _opening.selection = TextSelection(
                              baseOffset: 0,
                              extentOffset: _opening.text.length,
                            );
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _online && !_busy ? _open : null,
                        child: Text(t('shiftOpen')),
                      ),
                    ] else if (shift != null && _receipt == null) ...[
                      Text(
                        '${t('shiftNumber')}: #${shift.shiftNumber ?? shift.fields['shiftNumber'] ?? '—'}',
                      ),
                      Text(
                        '${t('shiftOpenedAt')}: ${shift.startTime?.toLocal() ?? '—'}',
                      ),
                      Text(
                        '${t('shiftOpeningCash')}: ${_money(shift.openingBalance)}',
                      ),
                      Text(
                        '${t('shiftSalesCount')}: ${shift.salesCount ?? '—'}',
                      ),
                      Text(
                        '${t('shiftSalesTotal')}: ${_money(shift.totalSales)}',
                      ),
                      Text('${t('shiftPendingCount')}: $_pending'),
                      if (shift.status == 'needs_reconciliation')
                        Text(t('shiftReconciliation')),
                      if (shift.status == 'closing') Text(t('shiftClosing')),
                      if (!_closeForm)
                        FilledButton(
                          onPressed: _online && !_busy && shift.status == 'open'
                              ? () => setState(() {
                                  _closeForm = true;
                                })
                              : null,
                          child: Text(t('shiftClose')),
                        ),
                      if (_closeForm) ...[
                        Text(t('shiftBlindCount')),
                        TextField(
                          controller: _counted,
                          focusNode: _countedFocus,
                          enabled: !_ambiguous,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [_cashInputFormatter],
                          decoration: InputDecoration(
                            labelText: t('shiftCountedCash'),
                            hintText: '0.00',
                          ),
                          onTap: () {
                            if (_counted.text.isNotEmpty) {
                              _counted.selection = TextSelection(
                                baseOffset: 0,
                                extentOffset: _counted.text.length,
                              );
                            }
                          },
                        ),
                        TextField(
                          controller: _notes,
                          enabled: !_ambiguous,
                          decoration: InputDecoration(
                            labelText: t('shiftNotes'),
                          ),
                        ),
                        if (_reasonRequired)
                          TextField(
                            controller: _reason,
                            enabled: !_ambiguous,
                            decoration: InputDecoration(
                              labelText: t('shiftReason'),
                            ),
                          ),
                        FilledButton(
                          onPressed: _online && !_busy
                              ? () => _close(retry: _ambiguous)
                              : null,
                          child: Text(
                            _ambiguous
                                ? t('shiftRetrySameOperation')
                                : t('shiftSubmitCount'),
                          ),
                        ),
                      ],
                      if (_ambiguous)
                        OutlinedButton(
                          onPressed: _refresh,
                          child: Text(t('retry')),
                        ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  String _money(Object? amount) {
    final number = amount is num
        ? amount.toDouble()
        : double.tryParse('$amount');
    return number == null ? '—' : number.toStringAsFixed(2);
  }

  Widget _receiptView(Tr t, Map<String, Object?> fields) {
    final report = ShiftReportData.fromCloseResponse(
      fields: fields,
      openingShift: _closedOpeningShift ?? _shift!,
      labels: {
        'number': t('shiftNumber'),
        'opening': t('shiftOpeningCash'),
        'salesCount': t('shiftSalesCount'),
        'salesTotal': t('shiftSalesTotal'),
        'expected': t('shiftExpectedCash'),
        'bank': t('shiftBankTotal'),
        'click': t('shiftClickTotal'),
        'credit': t('shiftCreditTotal'),
        'counted': t('shiftCountedCash'),
        'variance': t('shiftVariance'),
        'reason': t('shiftReason'),
        'notes': t('shiftNotes'),
        'opened': t('shiftOpenedAt'),
        'closed': t('shiftClosedAt'),
        'cashier': t('shiftCashier'),
        'branch': t('shiftBranch'),
      },
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (fields['cashNotDeliveredAmount'] is num)
              Text(t('shiftCashNotDelivered', {
                'amount': _money(fields['cashNotDeliveredAmount']),
              })),
            Text(
              t('shiftReceipt'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            ShiftReportPage(report: report),
          ],
        ),
      ),
    );
  }
}

/// Arabic-Indic / Persian digits and the Arabic decimal separator to ASCII.
/// Thousands separators are dropped. Display-side only; the API gets a number.
String normalizeCashDigits(String input) {
  final out = StringBuffer();
  for (final unit in input.runes) {
    if (unit >= 0x0660 && unit <= 0x0669) {
      out.writeCharCode(0x30 + unit - 0x0660);
    } else if (unit >= 0x06F0 && unit <= 0x06F9) {
      out.writeCharCode(0x30 + unit - 0x06F0);
    } else if (unit == 0x066B || unit == 0x066C) {
      if (unit == 0x066B) out.write('.');
    } else {
      out.writeCharCode(unit);
    }
  }
  return out.toString();
}
