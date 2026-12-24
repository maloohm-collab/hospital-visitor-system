import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:arabic_reshaper/arabic_reshaper.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../widgets/internal_screen_app_bar.dart';
import '../widgets/app_search_field.dart';
import '../widgets/message_reactions.dart';

class ReportCenterScreen extends StatefulWidget {
  const ReportCenterScreen({super.key, required this.userRole});
  final String userRole;
  @override
  State<ReportCenterScreen> createState() => _ReportCenterScreenState();
}

class _ReportCenterScreenState extends State<ReportCenterScreen> {
  static const navy = Color(0xFF082B55), teal = Color(0xFF12B8B0);
  String _searchTerm = '';
  final Set<String> _selectedReportIds = <String>{};
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _reportsStream;
  User? get user => FirebaseAuth.instance.currentUser;
  bool get admin => widget.userRole == 'admin';
  bool get supervisor => widget.userRole == 'supervisor';

  @override
  void initState() {
    super.initState();
    _reportsStream = _query().snapshots();
  }

  Query<Map<String, dynamic>> _query() {
    Query<Map<String, dynamic>> q = FirebaseFirestore.instance.collection('duty_reports');
    if (admin) {
      q = q.where('status', whereIn: ['forwarded', 'acknowledged']);
    } else if (!supervisor) {
      q = q.where('createdBy', isEqualTo: user?.uid);
    } else {
      // Supervisors may review reports submitted by officers and their own internal reports.
      return q;
    }
    return q;
  }

  void _message(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  // Notify the recipient group after saving, without duplicating the report
  // if a notification cannot be delivered.
  Future<void> _notifyReportRecipients({
    required String reportId,
    required String recipientRole,
    required String reportTitle,
    String? recipientUid,
  }) async {
    final sender = user;
    if (sender == null) return;
    try {
      final db = FirebaseFirestore.instance;
      final recipients = await db.collection('users')
          .where('role', isEqualTo: recipientRole)
          .where('status', isEqualTo: 'active')
          .get();
      for (final recipient in recipients.docs) {
        if (recipient.id == sender.uid || (recipientUid != null && recipient.id != recipientUid)) continue;
        final notification = db.collection('notifications').doc();
        await notification.set({
          'notificationId': notification.id,
          'recipientUid': recipient.id,
          'recipientRole': recipientRole,
          'senderUid': sender.uid,
          'senderEmail': sender.email ?? '',
          'senderName': sender.displayName ?? sender.email ?? 'مستخدم',
          'title': 'تقرير جديد',
          'body': reportTitle,
          'priority': 'normal',
          'read': false,
          'kind': 'duty_report',
          'relatedId': reportId,
          'relatedType': 'duty_reports',
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    } on FirebaseException catch (e) {
      _message('تم حفظ التقرير، لكن تعذر إرسال بعض الإشعارات (${e.code}).');
    } catch (_) {
      _message('تم حفظ التقرير، لكن تعذر إرسال بعض الإشعارات.');
    }
  }

  Future<void> _compose({DocumentSnapshot<Map<String, dynamic>>? doc}) async {
    if (admin) {
      _message('إنشاء التقارير متاح لضباط الأمن والمشرفين؛ تستقبل الإدارة التقارير المرفوعة وتؤكد استلامها.');
      return;
    }
    final old = doc?.data() ?? {};
    final key = GlobalKey<FormState>();
    final title = TextEditingController(text: old['title'] as String? ?? '');
    final body = TextEditingController(text: old['body'] as String? ?? '');
    final employee = TextEditingController(text: old['employeeName'] as String? ?? '');
    String type = old['type'] as String? ?? (supervisor ? 'shift_summary' : 'security_incident');
    String priority = old['priority'] as String? ?? 'normal';
    String destination = old['recipientUid'] != null ? 'specific_supervisor' : (old['destination'] as String? ?? (supervisor ? 'internal' : 'supervisor'));
    String? selectedSupervisor = old['recipientUid'] as String?;
    final supervisorsFuture = FirebaseFirestore.instance.collection('users')
        .where('role', isEqualTo: 'supervisor')
        .where('status', isEqualTo: 'active').get();
    bool busy = false;
    final reportRef = doc?.reference ?? FirebaseFirestore.instance.collection('duty_reports').doc();
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (sheet) => StatefulBuilder(builder: (ctx, refresh) => Padding(
        padding: EdgeInsets.fromLTRB(18, 18, 18, MediaQuery.of(ctx).viewInsets.bottom + 18),
        child: Form(key: key, child: SingleChildScrollView(child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(doc == null ? 'إنشاء تقرير' : 'تعديل التقرير',
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: navy)),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(value: type,
              decoration: const InputDecoration(labelText: 'نوع التقرير'),
              items: [
                const DropdownMenuItem(value: 'security_incident', child: Text('حادث أو ملاحظة أمنية')),
                if (supervisor) const DropdownMenuItem(value: 'shift_summary', child: Text('سير المناوبة')),
                if (supervisor) ...[
                  const DropdownMenuItem(value: 'technical_note', child: Text('ملاحظة فنية')),
                  const DropdownMenuItem(value: 'recommendation_positive', child: Text('توصية إيجابية')),
                  const DropdownMenuItem(value: 'recommendation_concern', child: Text('ملاحظة مهنية سرية')),
                ],
              ], onChanged: (v) { if (v != null) refresh(() => type = v); }),
            const SizedBox(height: 12),
            TextFormField(controller: title, decoration: const InputDecoration(labelText: 'عنوان التقرير'),
              validator: (v) => v == null || v.trim().length < 4 ? 'أدخل عنوانًا واضحًا' : null),
            const SizedBox(height: 12),
            TextFormField(
              controller: employee,
              decoration: const InputDecoration(
                labelText: 'اسم الموظف المعني بالتقرير (اختياري)',
                helperText: 'اكتب اسم الشخص الذي يتناوله التقرير، إن وُجد',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: body, minLines: 4, maxLines: 8,
              decoration: const InputDecoration(labelText: 'تفاصيل التقرير والإجراء المتخذ', alignLabelWithHint: true),
              validator: (v) => v == null || v.trim().length < 10 ? 'أضف تفاصيل كافية' : null),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(value: priority,
              decoration: const InputDecoration(labelText: 'الأولوية'),
              items: const [
                DropdownMenuItem(value: 'normal', child: Text('عادي')),
                DropdownMenuItem(value: 'important', child: Text('مهم')),
                DropdownMenuItem(value: 'urgent', child: Text('عاجل')),
              ], onChanged: (v) { if (v != null) refresh(() => priority = v); }),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(value: destination,
              decoration: const InputDecoration(labelText: 'إرسال إلى'),
              items: [
                const DropdownMenuItem(value: 'admin', child: Text('مدير الموقع')),
                const DropdownMenuItem(value: 'supervisor', child: Text('المشرفين')),
                const DropdownMenuItem(value: 'specific_supervisor', child: Text('مشرف معين')),
                const DropdownMenuItem(value: 'all', child: Text('الجميع')),
                if (supervisor) const DropdownMenuItem(value: 'internal', child: Text('حفظ داخلي')),
              ], onChanged: doc != null ? null : (v) { if (v != null) refresh(() => destination = v); }),
            if (destination == 'specific_supervisor')
              FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
                future: supervisorsFuture,
                builder: (context, snapshot) {
                  if (snapshot.hasError) return const Text('تعذر تحميل المشرفين');
                  if (!snapshot.hasData) return const LinearProgressIndicator();
                  final docs = snapshot.data!.docs;
                  if (docs.isEmpty) return const Text('لا يوجد مشرفون نشطون');
                  return DropdownButtonFormField<String>(
                    value: docs.any((d) => d.id == selectedSupervisor) ? selectedSupervisor : null,
                    decoration: const InputDecoration(labelText: 'اختر المشرف'),
                    items: docs.map((d) => DropdownMenuItem(value: d.id,
                      child: Text((d.data()['displayName'] ?? d.id).toString()))).toList(),
                    onChanged: (v) => refresh(() => selectedSupervisor = v),
                    validator: (v) => v == null ? 'اختر المشرف المستلم' : null,
                  );
                },
              ),
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: busy ? null : () async {
              if (busy) return;
              if (!key.currentState!.validate()) {
                _message('يرجى استكمال الحقول المطلوبة');
                return;
              }
              final sender = user;
              if (sender == null) {
                _message('انتهت جلسة الدخول. سجل الدخول مجددًا.');
                return;
              }
              if (destination == 'specific_supervisor' && selectedSupervisor == null) {
                _message('اختر المشرف المستلم أولاً');
                return;
              }
              refresh(() => busy = true);
              try {
                final ref = reportRef;
                final now = FieldValue.serverTimestamp();
                if (doc == null) {
                  final profileSnapshot = await FirebaseFirestore.instance.collection('users').doc(sender.uid).get().timeout(const Duration(seconds: 15));
                  final profileData = profileSnapshot.data() ?? <String, dynamic>{};
                  final profileName = (profileData['displayName'] as String? ?? sender.displayName ?? '').trim();
                  final profilePhone = (profileData['phone'] as String? ?? '').trim();
                  await ref.set({
                    'reportId': ref.id, 'type': type, 'title': title.text.trim(),
                    'body': body.text.trim(), 'employeeName': employee.text.trim(),
                    'priority': priority, 'destination': destination == 'specific_supervisor' ? 'supervisor' : destination,
                    'recipientUid': destination == 'specific_supervisor' ? selectedSupervisor : null,
                    'status': destination == 'admin' || destination == 'all' ? 'forwarded' : destination == 'internal' ? 'saved' : 'submitted',
                    'createdBy': sender.uid, 'createdByEmail': sender.email ?? '',
                    'createdByName': profileName.isEmpty ? 'غير مسجل' : profileName,
                    'createdByPhone': profilePhone,
                    'createdByRole': widget.userRole, 'createdAt': now, 'updatedAt': now,
                  });

                } else {
                  final previous = doc!.data() ?? <String, dynamic>{};
                  final historyRef = ref.collection('edit_history').doc();
                  final batch = FirebaseFirestore.instance.batch();
                  batch.set(historyRef, {
                    'historyId': historyRef.id,
                    'editedBy': sender.uid,
                    'editedAt': FieldValue.serverTimestamp(),
                    'previousTitle': previous['title'] ?? '',
                    'previousBody': previous['body'] ?? '',
                    'previousEmployeeName': previous['employeeName'] ?? '',
                    'previousPriority': previous['priority'] ?? 'normal',
                  });
                  batch.update(ref, {
                    'title': title.text.trim(),
                    'body': body.text.trim(),
                    'employeeName': employee.text.trim(),
                    'priority': priority,
                    'lastEditedAt': now,
                    'lastEditHistoryId': historyRef.id,
                    'updatedAt': now,
                    'editCount': (previous['editCount'] is int ? previous['editCount'] as int : 0) + 1,
                  });
                  await batch.commit();
                }
                // The report is saved. Notification delivery must not block the form.
                final reportTitle = title.text.trim();
                final target = destination;
                final targetUid = selectedSupervisor;
                if (ctx.mounted) Navigator.pop(sheet);
                _message(doc != null ? 'تم تحديث التقرير' : target == 'internal' ? 'تم حفظ التقرير الداخلي' : 'تم إرسال التقرير إلى الجهة المحددة');
                if (doc == null) {
                  if (target == 'supervisor' || target == 'specific_supervisor' || target == 'all') {
                    unawaited(_notifyReportRecipients(reportId: ref.id, recipientRole: 'supervisor',
                      reportTitle: reportTitle, recipientUid: target == 'specific_supervisor' ? targetUid : null));
                  }
                  if (target == 'admin' || target == 'all') {
                    unawaited(_notifyReportRecipients(reportId: ref.id, recipientRole: 'admin', reportTitle: reportTitle));
                  }
                }
              } on FirebaseException catch (e) {
                if (ctx.mounted) refresh(() => busy = false);
                _message(e.code == 'permission-denied' ? 'قواعد الأمان لا تسمح بهذه العملية؛ يجب نشر قواعد Firestore الجديدة.' : 'تعذر الحفظ (${e.code})');
              } catch (_) {
                if (ctx.mounted) refresh(() => busy = false);
                _message('تعذر حفظ التقرير. تحقق من الاتصال ثم أعد المحاولة.');
              }
            }, icon: const Icon(Icons.save_rounded),
              label: Text(busy ? 'جارٍ الحفظ...' : doc != null ? 'حفظ التعديل' : supervisor && destination == 'internal' ? 'حفظ التقرير الداخلي' : 'إرسال التقرير'),
              style: FilledButton.styleFrom(backgroundColor: teal, foregroundColor: Colors.white)),
          ],
        ))),
      )),
    );
    title.dispose(); body.dispose(); employee.dispose();
  }

  bool _withinOwnerActionWindow(Map<String, dynamic> d) {
    final created = d['createdAt'];
    if (created is! Timestamp) return false;
    return DateTime.now().isBefore(
      created.toDate().add(const Duration(minutes: 10)),
    );
  }

  bool _hasBeenReviewed(Map<String, dynamic> d) =>
      d['reviewedAt'] is Timestamp ||
      d['adminReadAt'] is Timestamp ||
      d['adminConfirmedAt'] is Timestamp ||
      d['status'] == 'acknowledged';

  bool _canEdit(Map<String, dynamic> d) =>
      d['createdBy'] == user?.uid &&
      d['deletedForEveryone'] != true &&
      _withinOwnerActionWindow(d) &&
      !_hasBeenReviewed(d);

  // Deletion follows role and report status: admins can remove reports addressed
  // to them; supervisors can remove submitted supervisor reports and their own eligible reports.
  bool _canDelete(Map<String, dynamic> d) {
    if (admin) {
      return (d['destination'] == 'admin' || d['destination'] == 'all') &&
          (d['status'] == 'forwarded' || d['status'] == 'acknowledged');
    }
    if (supervisor) {
      return (d['destination'] == 'supervisor' && d['status'] == 'submitted') ||
          (d['createdBy'] == user?.uid &&
              d['destination'] == 'internal' &&
              d['status'] == 'saved') ||
          (d['createdBy'] == user?.uid &&
              d['destination'] == 'admin' &&
              (d['status'] == 'forwarded' || d['status'] == 'acknowledged'));
    }
    return d['createdBy'] == user?.uid &&
        d['destination'] == 'internal' &&
        d['status'] == 'saved';
  }

  bool _canDeleteForEveryone(Map<String, dynamic> d) =>
      d['createdBy'] == user?.uid &&
      d['deletedForEveryone'] != true &&
      _withinOwnerActionWindow(d) &&
      !_hasBeenReviewed(d);

  Future<void> _deleteForEveryone(
      DocumentSnapshot<Map<String, dynamic>> doc) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف التقرير لدى الجميع؟'),
        content: const Text(
          'سيختفي محتوى التقرير عن جميع المستلمين، وسيظهر لهم إشعار بأنه تم حذف التقرير. ستبقى نسخة توثيقية محفوظة لدى النظام. هذا الخيار متاح خلال 10 دقائق من الإرسال وقبل المراجعة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('حذف لدى الجميع'),
          ),
        ],
      ),
    );
    if (yes != true || user == null) return;
    try {
      final data = doc.data() ?? <String, dynamic>{};
      final archiveRef = doc.reference.collection('deletion_archive').doc();
      final batch = FirebaseFirestore.instance.batch();
      batch.set(archiveRef, {
        'archiveId': archiveRef.id,
        'reportId': doc.id,
        'title': data['title'] ?? '',
        'body': data['body'] ?? '',
        'employeeName': data['employeeName'] ?? '',
        'priority': data['priority'] ?? 'normal',
        'createdBy': data['createdBy'] ?? '',
        'archivedBy': user!.uid,
        'archivedAt': FieldValue.serverTimestamp(),
      });
      batch.update(doc.reference, {
        'title': '[تم حذف التقرير]',
        'body': '',
        'employeeName': '',
        'deletedForEveryone': true,
        'deletedAt': FieldValue.serverTimestamp(),
        'deletedBy': user!.uid,
        'deletionArchiveId': archiveRef.id,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();
      _message('تم حذف التقرير لدى الجميع مع حفظ نسخة توثيقية لدى الإدارة.');
    } on FirebaseException catch (e) {
      _message(
        e.code == 'permission-denied'
            ? 'انتهت مهلة الحذف أو تمت مراجعة التقرير، أو لم تسمح قواعد Firestore بالعملية.'
            : 'تعذر حذف التقرير لدى الجميع (${e.code}).',
      );
    }
  }

  bool _isHiddenForCurrentUser(Map<String, dynamic> d) =>
      (d['hiddenFor'] as List<dynamic>? ?? const []).contains(user?.uid);

  Future<void> _hideFromMyList(
      DocumentSnapshot<Map<String, dynamic>> doc) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إزالة التقرير من قائمتك؟'),
        content: const Text(
          'سيختفي التقرير من قائمتك فقط، ولن يُحذف من قوائم المشرف أو الإدارة أو من قاعدة البيانات.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('إزالة من قائمتي'),
          ),
        ],
      ),
    );
    if (yes != true || user == null) return;
    try {
      await doc.reference.update({
        'hiddenFor': FieldValue.arrayUnion([user!.uid]),
      });
      _message('تمت إزالة التقرير من قائمتك فقط.');
    } on FirebaseException catch (e) {
      _message(
        e.code == 'permission-denied'
            ? 'قواعد Firestore الحالية لا تسمح بإخفاء التقرير بعد. انشر تحديث القواعد ثم أعد المحاولة.'
            : 'تعذر إزالة التقرير (' + e.code + ').',
      );
    }
  }

  Future<void> _deleteSelectedReports(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> reports) async {
    if (!admin) return;
    final targets = reports.where((doc) =>
      _selectedReportIds.contains(doc.id) && _canDelete(doc.data())).toList();
    if (targets.isEmpty) {
      _message('حدد تقريراً واحداً على الأقل للحذف.');
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف التقارير المحددة؟'),
        content: Text('سيتم حذف ${targets.length} تقرير من صندوق الإدارة نهائياً.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف التقارير'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      for (var start = 0; start < targets.length; start += 400) {
        final batch = FirebaseFirestore.instance.batch();
        for (final doc in targets.skip(start).take(400)) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
      if (mounted) {
        setState(() => _selectedReportIds.removeAll(targets.map((doc) => doc.id)));
        _message('تم حذف ${targets.length} تقرير بنجاح.');
      }
    } on FirebaseException catch (error) {
      _message('تعذر حذف التقارير المحددة (${error.code}).');
    }
  }

  Future<void> _delete(DocumentSnapshot<Map<String, dynamic>> doc) async {
    final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('حذف التقرير؟'), content: const Text('لا يمكن التراجع عن الحذف.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف')),
      ],
    ));
    if (yes != true) return;
    try { await doc.reference.delete(); _message('تم حذف التقرير'); }
    on FirebaseException catch (e) { _message('تعذر الحذف (${e.code})؛ قد لا تملك الصلاحية.'); }
  }

  String _shapeArabic(String value) => ArabicReshaper.instance.reshape(value);

  Future<File> _pdf(Map<String, dynamic> d) async {
    final regular = await PdfGoogleFonts.cairoRegular(), bold = await PdfGoogleFonts.cairoBold();
    final pdf = pw.Document();
    final ts = d['createdAt'] is Timestamp ? (d['createdAt'] as Timestamp).toDate() : DateTime.now();
    final typeLabel = switch (d['type']) {
      'security_incident' => 'حادث أو ملاحظة أمنية',
      'shift_summary' => 'تقرير سير المناوبة',
      'technical_note' => 'ملاحظة فنية',
      'recommendation_positive' => 'توصية إيجابية',
      'recommendation_concern' => 'ملاحظة مهنية سرية',
      _ => 'تقرير مناوبة',
    };
    final priorityLabel = switch (d['priority']) {
      'urgent' => 'عاجل',
      'important' => 'مهم',
      _ => 'عادي',
    };
    final senderName =
        (d['createdByName'] as String? ?? '').trim().isNotEmpty
            ? (d['createdByName'] as String).trim()
            : 'غير مسجل';
    final senderRole = d['createdByRole'] == 'supervisor'
        ? 'مشرف'
        : d['createdByRole'] == 'security_officer'
            ? 'ضابط أمن'
            : 'مستخدم النظام';
    var reviewerName = (d['reviewedByName'] as String? ?? '').trim();
    final reviewerUid = (d['reviewedBy'] as String? ?? '').trim();
    if (reviewerName.isEmpty && reviewerUid.isNotEmpty) {
      try {
        final reviewerDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(reviewerUid)
            .get();
        reviewerName = (reviewerDoc.data()?['displayName'] as String? ?? '').trim();
      } catch (_) {
        // Keep the explicit unavailable label; never substitute the report author.
      }
    }
    final destinationLabel = switch (d['destination']) {
      'admin' => 'مدير الموقع',
      'all' => 'الجميع',
      'supervisor' => d['recipientUid'] != null ? 'مشرف معين' : 'المشرفون',
      _ => 'داخلي',
    };
    final statusLabel = switch (d['status']) {
      'submitted' => 'بانتظار المراجعة',
      'forwarded' => 'مرفوع للإدارة',
      'acknowledged' => 'تم تأكيد الاستلام',
      'saved' => 'محفوظ داخلياً',
      _ => 'غير محدد',
    };
    final supervisorName = d['createdByRole'] == 'supervisor'
        ? senderName
        : reviewerName;
    final supervisorStamp = supervisorName.isEmpty
        ? ''
        : d['createdByRole'] == 'supervisor'
            ? 'توقيع المشرف كاتب التقرير: $supervisorName'
            : 'رُفع إلى الإدارة واعتمده المشرف: $supervisorName';
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (_) => [
        pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  pw.Text(
                    _shapeArabic('مستشفى الزرقاء الحكومي'),
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(
                      font: bold, fontSize: 24, color: PdfColors.black,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    _shapeArabic('شركة الصخرة للخدمات والاستشارات الأمنية'),
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(
                      font: bold, fontSize: 14, color: PdfColors.black,
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 7),
              pw.Container(height: 1.3, color: PdfColors.black),
              pw.SizedBox(height: 10),
              pw.Text(
                _shapeArabic(d['title'] as String? ?? 'تقرير المناوبة'),
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                  font: bold, fontSize: 19, color: PdfColors.black,
                ),
              ),
              pw.SizedBox(height: 16),
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black),
                  borderRadius: pw.BorderRadius.circular(5),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Text(_shapeArabic('نوع التقرير: $typeLabel'),
                      style: pw.TextStyle(font: regular, fontSize: 14, color: PdfColors.black)),
                    pw.SizedBox(height: 5),
                    pw.Text(_shapeArabic('جهة التقرير: $destinationLabel'),
                      style: pw.TextStyle(font: regular, fontSize: 14, color: PdfColors.black)),
                    pw.SizedBox(height: 5),
                    pw.Text(_shapeArabic('حالة التقرير: $statusLabel'),
                      style: pw.TextStyle(font: regular, fontSize: 14, color: PdfColors.black)),
                    pw.SizedBox(height: 5),
                    pw.Text(_shapeArabic('الأولوية: $priorityLabel'),
                      style: pw.TextStyle(font: regular, fontSize: 14, color: PdfColors.black)),
                    pw.SizedBox(height: 5),
                    pw.Text(_shapeArabic('التاريخ والوقت: ${DateFormat('yyyy/MM/dd  HH:mm').format(ts)}'),
                      style: pw.TextStyle(font: regular, fontSize: 14, color: PdfColors.black)),
                    pw.SizedBox(height: 5),
                    pw.Text(_shapeArabic('كاتب التقرير: $senderName — $senderRole'),
                      style: pw.TextStyle(font: bold, fontSize: 14, color: PdfColors.black)),
                    pw.SizedBox(height: 5),
                    pw.Text(_shapeArabic('هاتف كاتب التقرير: ${d['createdByPhone'] ?? 'غير مسجل'}'),
                      style: pw.TextStyle(font: regular, fontSize: 14, color: PdfColors.black)),
                    if ((d['employeeName'] as String? ?? '').trim().isNotEmpty) ...[
                      pw.SizedBox(height: 5),
                      pw.Text(_shapeArabic('الموظف المعني بالتقرير: ${d['employeeName']}'),
                        style: pw.TextStyle(font: bold, fontSize: 14, color: PdfColors.black)),
                    ] else ...[
                      pw.SizedBox(height: 5),
                      pw.Text(_shapeArabic('الموظف المعني: لم يُحدد في التقرير'),
                        style: pw.TextStyle(font: regular, fontSize: 14, color: PdfColors.black)),
                    ],
                  ],
                ),
              ),
              pw.SizedBox(height: 18),
              pw.Text(_shapeArabic('تفاصيل التقرير'),
                style: pw.TextStyle(font: bold, fontSize: 14, color: PdfColors.black)),
              pw.SizedBox(height: 7),
              pw.Text(_shapeArabic(d['body'] as String? ?? ''),
                style: pw.TextStyle(font: regular, fontSize: 14, lineSpacing: 5, color: PdfColors.black)),
              pw.SizedBox(height: 18),
              pw.Text(_shapeArabic('الرقم المرجعي: ${d['reportId'] ?? ''}'),
                style: pw.TextStyle(font: regular, fontSize: 14, color: PdfColors.black)),
              pw.SizedBox(height: 26),
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(
                    color: d['createdByRole'] == 'supervisor'
                        ? PdfColors.blueGrey700
                        : PdfColors.grey600,
                    width: 1.4,
                  ),
                  borderRadius: pw.BorderRadius.circular(7),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Text(_shapeArabic('بيانات الاعتماد والتوثيق'),
                      style: pw.TextStyle(font: bold, fontSize: 14, color: PdfColors.black)),
                    pw.SizedBox(height: 8),
                    pw.Text(_shapeArabic('أُعدّ التقرير بواسطة: $senderName ($senderRole)'),
                      style: pw.TextStyle(font: regular, fontSize: 14, color: PdfColors.black)),
                    if (supervisorStamp.isNotEmpty) ...[
                      pw.SizedBox(height: 8),
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: PdfColors.black, width: 1.2),
                          borderRadius: pw.BorderRadius.circular(5),
                        ),
                        child: pw.Text(_shapeArabic(supervisorStamp),
                          textAlign: pw.TextAlign.center,
                          style: pw.TextStyle(font: bold, fontSize: 14, color: PdfColors.black)),
                      ),
                    ] else if (d['createdByRole'] == 'security_officer') ...[
                      pw.SizedBox(height: 6),
                      pw.Text(_shapeArabic('حالة التقرير: مقدم للمراجعة الإشرافية'),
                        style: pw.TextStyle(font: regular, fontSize: 14, color: PdfColors.black)),
                    ],
                    pw.SizedBox(height: 7),
                    pw.Text(_shapeArabic('الرقم المرجعي: ${d['reportId'] ?? ''}'),
                      style: pw.TextStyle(font: regular, fontSize: 14, color: PdfColors.black)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ));
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory('${dir.path}/تقارير_المناوبة');
    if (!await folder.exists()) await folder.create(recursive: true);
    final file = File('${folder.path}/report_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.pdf');
    await file.writeAsBytes(await pdf.save(), flush: true);
    return file;
  }

  Future<void> _markReportRead(DocumentSnapshot<Map<String, dynamic>> doc) async {
    final report = doc.data() ?? <String, dynamic>{};
    final uid = user?.uid ?? '';
    final ownerUid = (report['createdBy'] ?? '').toString();
    if (uid.isEmpty || uid == ownerUid) return;
    try {
      final viewRef = doc.reference.collection('views').doc(uid);
      final existingView = await viewRef.get();
      if (!existingView.exists) {
        await viewRef.set({
          'viewerUid': uid,
          'viewedAt': FieldValue.serverTimestamp(),
        });
        await MessageReactions.notifyViewed(
          contentRef: doc.reference,
          ownerUid: ownerUid,
          contentLabel: 'التقرير',
        );
      }
      if (admin && report['adminReadAt'] is! Timestamp) {
        await doc.reference.update({'adminReadAt': FieldValue.serverTimestamp()});
      }
    } on FirebaseException catch (error) {
      _message('تعذر تسجيل قراءة التقرير (${error.code}).');
    }
  }

  Future<void> _previewReport(Map<String, dynamic> d) async {
    try {
      final file = await _pdf(d);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: const InternalScreenAppBar(title: 'معاينة التقرير'),
            body: PdfPreview(
              canChangeOrientation: false,
              canChangePageFormat: false,
              allowPrinting: true,
              allowSharing: true,
              build: (_) => file.readAsBytes(),
            ),
          ),
        ),
      );
    } catch (_) {
      _message('تعذر فتح التقرير. حاول مجددًا.');
    }
  }

  Future<void> _pdfAction(Map<String, dynamic> d, bool share) async {
    try {
      final file = await _pdf(d);
      if (share) {
        await Share.shareXFiles([XFile(file.path, mimeType: 'application/pdf')], text: 'تقرير المستشفى: ${d['title'] ?? ''}');
      } else if (mounted) {
        final savedPath = await FilePicker.platform.saveFile(
          dialogTitle: 'حفظ نسخة PDF',
          fileName: file.uri.pathSegments.last,
          type: FileType.custom,
          allowedExtensions: ['pdf'],
          bytes: await file.readAsBytes(),
        );
        if (savedPath != null) {
          _message('تم حفظ نسخة PDF في الموقع الذي اخترته.');
        } else if (mounted) {
          await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => Scaffold(
            appBar: const InternalScreenAppBar(title: 'معاينة وطباعة PDF'),
            body: PdfPreview(canChangeOrientation: false, canChangePageFormat: false,
              allowPrinting: true, allowSharing: true, build: (_) => file.readAsBytes()))));
        }
      }
    } catch (_) { _message('تعذر إنشاء PDF. تحقق من الاتصال لتحميل خط PDF ثم حاول مجددًا.'); }
  }

  Future<void> _confirmReceivedReport(
      DocumentSnapshot<Map<String, dynamic>> doc) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد استلام التقرير؟'),
        content: const Text(
          'سيتم تسجيل أن الإدارة راجعت التقرير وأكدت استلامه. سيبقى التقرير محفوظًا ويمكن الرجوع إليه.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('رجوع'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('تأكيد الاستلام'),
          ),
        ],
      ),
    );
    if (yes != true || user == null) return;
    try {
      await doc.reference.update({
        'status': 'acknowledged',
        'adminConfirmedBy': user!.uid,
        'adminConfirmedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      _message('تم تأكيد استلام التقرير.');
    } on FirebaseException catch (e) {
      _message(
        e.code == 'permission-denied'
            ? 'قواعد Firestore الحالية لا تسمح بتأكيد الاستلام بعد. انشر تحديث القواعد ثم أعد المحاولة.'
            : 'تعذر تأكيد التقرير (' + e.code + ').',
      );
    }
  }

  Future<void> _review(DocumentSnapshot<Map<String, dynamic>> doc, bool forward) async {
    try {
      final reviewerUid = user?.uid;
      if (reviewerUid == null) return;
      final reviewerSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(reviewerUid)
          .get();
      final reviewerProfile = reviewerSnapshot.data() ?? const <String, dynamic>{};
      final reviewerName =
          (reviewerProfile['displayName'] as String? ?? '').trim();
      if (reviewerName.isEmpty) {
        _message('تعذر اعتماد التقرير: اسم المشرف غير مسجل في ملف الحساب.');
        return;
      }
      await doc.reference.update({
        'status': forward ? 'forwarded' : 'saved',
        'destination': forward ? 'admin' : 'supervisor',
        'reviewedBy': reviewerUid,
        'reviewedByName': reviewerName,
        'reviewedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (forward) {
        await _notifyReportRecipients(
          reportId: doc.id,
          recipientRole: 'admin',
          reportTitle: (doc.data()?['title'] ?? 'تقرير').toString(),
        );
      }
      _message(forward ? 'تم رفع التقرير للإدارة' : 'تم إبقاء التقرير ضمن التقارير الداخلية');
    } on FirebaseException catch (e) { _message('تعذر تحديث التقرير (${e.code}).'); }
  }


  Widget _reviewerIdentity(Map<String, dynamic> data) {
    final authorName = (data['createdByName'] as String? ?? '').trim();
    if (data['createdByRole'] == 'supervisor' && authorName.isNotEmpty) {
      return Text(
        'كاتب التقرير (مشرف): $authorName',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 12,
          color: Color(0xFF315A83),
          fontWeight: FontWeight.w800,
        ),
      );
    }
    final reviewerName = (data['reviewedByName'] as String? ?? '').trim();
    final reviewerUid = (data['reviewedBy'] as String? ?? '').trim();
    if (reviewerName.isNotEmpty) {
      return Text(
        'راجعه ورفعه المشرف: $reviewerName',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 12,
          color: Color(0xFF315A83),
          fontWeight: FontWeight.w800,
        ),
      );
    }
    if (reviewerUid.isEmpty) return const SizedBox.shrink();
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: FirebaseFirestore.instance.collection('users').doc(reviewerUid).get(),
      builder: (context, snapshot) {
        final name = (snapshot.data?.data()?['displayName'] as String? ?? '').trim();
        if (name.isEmpty) return const SizedBox.shrink();
        return Text(
          'راجعه ورفعه المشرف: $name',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 12,
            color: Color(0xFF315A83),
            fontWeight: FontWeight.w800,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: InternalScreenAppBar(title: admin ? 'التقارير المرفوعة للإدارة' : supervisor ? 'تقارير المناوبة' : 'تقاريري'),
    floatingActionButton: admin ? null : FloatingActionButton.extended(
      onPressed: () => _compose(), icon: const Icon(Icons.note_add_rounded),
      label: const Text('تقرير جديد'), backgroundColor: teal, foregroundColor: Colors.white),
    body: Column(children: [
      Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _reportsStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Padding(padding: EdgeInsets.all(24),
            child: Text('تعذر تحميل التقارير. تحقق من قواعد Firestore والفهارس والاتصال.', textAlign: TextAlign.center)));
          if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          final docs = (snapshot.data?.docs ?? [])
              .where((doc) => !_isHiddenForCurrentUser(doc.data()))
              .where((doc) {
                final d = doc.data();
                final target = d['recipientUid'] as String?;
                if (target != null && target.isNotEmpty && target != user?.uid && d['createdBy'] != user?.uid) return false;
                if (admin && d['destination'] != 'admin' && d['destination'] != 'all') return false;
                if (supervisor && d['createdBy'] != user?.uid && d['destination'] == 'admin') return false;
                return true;
              })
              .where((doc) {
                final d = doc.data();
                return matchesSearchText(_searchTerm, [d['title'], d['body'], d['createdByName'], d['createdByPhone'], d['createdByEmail'], d['employeeName'], d['locationName'], d['reportId']]);
              })
              .toList()
            ..sort((a, b) {
              final at = a.data()['createdAt'];
              final bt = b.data()['createdAt'];
              if (at is Timestamp && bt is Timestamp) return bt.compareTo(at);
              return 0;
            });
          return Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 4), child: AppSearchField(hint: 'ابحث بعنوان التقرير أو اسم الموظف أو الهاتف أو الموقع...', onChanged: (v) => setState(() => _searchTerm = v))),
            if (admin)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: docs.isEmpty ? null : () => setState(() {
                          if (_selectedReportIds.length == docs.length) {
                            _selectedReportIds.clear();
                          } else {
                            _selectedReportIds
                              ..clear()
                              ..addAll(docs.where((doc) => _canDelete(doc.data())).map((doc) => doc.id));
                          }
                        }),
                        icon: const Icon(Icons.select_all_rounded),
                        label: Text(_selectedReportIds.length == docs.length ? 'إلغاء التحديد' : 'تحديد الكل'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _selectedReportIds.isEmpty ? null : () => _deleteSelectedReports(docs),
                        style: FilledButton.styleFrom(backgroundColor: Colors.red),
                        icon: const Icon(Icons.delete_sweep_outlined),
                        label: Text('حذف المحدد (${_selectedReportIds.length})'),
                      ),
                    ),
                  ],
                ),
              ),
            if (docs.isEmpty) Expanded(child: Center(child: Text(_searchTerm.isEmpty ? 'لا توجد تقارير لعرضها حاليًا.' : 'لا توجد تقارير مطابقة للبحث.')))
            else Expanded(child: ListView.builder(padding: const EdgeInsets.fromLTRB(14, 8, 14, 90),
            itemCount: docs.length, itemBuilder: (context, i) {
              final doc = docs[i], d = doc.data();
              final urgent = d['priority'] == 'urgent';
              final created = d['createdAt'] is Timestamp ? (d['createdAt'] as Timestamp).toDate() : null;
              final status = d['status'] == 'acknowledged'
                  ? 'تم تأكيد الاستلام'
                  : d['status'] == 'forwarded'
                      ? 'مرفوع للإدارة'
                      : d['status'] == 'saved'
                          ? 'داخلي'
                          : 'بانتظار المراجعة';
              final senderName = (d['createdByName'] as String? ?? '').trim();
              final senderPhone = (d['createdByPhone'] as String? ?? '').trim();
              return Card(
                elevation: 1,
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 12),
                shadowColor: const Color(0x100D1F35),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(
                    color: urgent ? const Color(0xFFE7B2AE) : const Color(0xFFDCE5ED),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (admin)
                      Checkbox(
                        value: _selectedReportIds.contains(doc.id),
                        onChanged: _canDelete(d) ? (value) => setState(() {
                          if (value == true) {
                            _selectedReportIds.add(doc.id);
                          } else {
                            _selectedReportIds.remove(doc.id);
                          }
                        }) : null,
                      ),
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: urgent ? const Color(0xFFFFF0EF) : const Color(0xFFEAF5F5),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        urgent ? Icons.priority_high_rounded : Icons.description_outlined,
                        color: urgent ? const Color(0xFFB42318) : teal,
                        size: 25,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        d['title'] as String? ?? 'تقرير',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 20, height: 1.4, fontWeight: FontWeight.w800, color: navy),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'كاتب التقرير: ${senderName.isNotEmpty ? senderName : (d['createdByEmail'] as String? ?? 'الاسم غير متاح')}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF173653)),
                      ),
                      Text(
                        d['createdByRole'] == 'supervisor' ? 'صفة الكاتب: مشرف' : 'صفة الكاتب: ضابط أمن',
                        style: const TextStyle(fontSize: 13, color: Color(0xFF526579), fontWeight: FontWeight.w600),
                      ),
                      if ((d['employeeName'] as String? ?? '').trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            'الموظف المعني: ${d['employeeName']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: Color(0xFF087E78), fontWeight: FontWeight.w800),
                          ),
                        ),
                      _reviewerIdentity(d),
                      if (senderPhone.isNotEmpty)
                        Text('هاتف الكاتب: $senderPhone', style: const TextStyle(fontSize: 11, color: Color(0xFF65788A))),
                      if (created != null)
                        Text(DateFormat('yyyy/MM/dd  HH:mm').format(created),
                          style: const TextStyle(fontSize: 12, color: Color(0xFF526579))),
                    ])),
                    Chip(label: Text(urgent ? 'عاجل' : d['priority'] == 'important' ? 'مهم' : 'عادي')),
                  ]),
                  const SizedBox(height: 12),
                  Text(
                    d['deletedForEveryone'] == true
                        ? 'تم حذف هذا التقرير بواسطة صاحبه.'
                        : d['body'] as String? ?? '',
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, height: 1.8, color: Color(0xFF172B45), fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'الجهة: ${d['destination'] == 'all' ? 'الجميع' : d['destination'] == 'admin' ? 'مدير الموقع' : d['recipientUid'] != null ? 'مشرف معين' : 'المشرفون'}  •  الحالة: $status',
                    style: const TextStyle(fontWeight: FontWeight.w800, color: navy),
                  ),
                  const SizedBox(height: 6),
                  MessageReactions(
                    contentRef: doc.reference,
                    ownerUid: (d['createdBy'] ?? '').toString(),
                    contentLabel: 'التقرير',
                    canReact: user?.uid != (d['createdBy'] ?? '').toString(),
                  ),
                  if (!admin && d['adminReadAt'] is Timestamp)
                    Text(
                      'اطّلعت الإدارة على التقرير ✓✓ • ${DateFormat('yyyy/MM/dd HH:mm').format((d['adminReadAt'] as Timestamp).toDate())}',
                      style: const TextStyle(
                        color: Color(0xFF16845B),
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  if (admin && d['adminReadAt'] is Timestamp)
                    const Text('تم تسجيل مراجعة التقرير ✓✓',
                      style: TextStyle(color: Color(0xFF16845B), fontWeight: FontWeight.w800)),
                  if (admin && d['status'] == 'forwarded') ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => _confirmReceivedReport(doc),
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text('تأكيد الاستلام والاستكمال'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF27865B),
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                  if (admin && d['status'] == 'acknowledged') ...[
                    const SizedBox(height: 8),
                    const Row(
                      children: [
                        Icon(Icons.verified_rounded, color: Color(0xFF27865B), size: 18),
                        SizedBox(width: 7),
                        Text(
                          'تم تأكيد الاستلام',
                          style: TextStyle(
                            color: Color(0xFF27865B),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const Divider(height: 20),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.start,
                    children: [
                      if (d['deletedForEveryone'] != true)
                        OutlinedButton.icon(
                          onPressed: () async {
                            await _markReportRead(doc);
                            await _previewReport(d);
                          },
                          icon: const Icon(Icons.visibility_outlined),
                          label: const Text('عرض التقرير'),
                        ),
                      if (d['deletedForEveryone'] != true)
                        OutlinedButton.icon(
                          onPressed: () => _pdfAction(d, true),
                          icon: const Icon(Icons.share_outlined),
                          label: const Text('مشاركة'),
                        ),
                      if (d['deletedForEveryone'] != true) ...[
                        if (_canEdit(d))
                          OutlinedButton.icon(
                            onPressed: () => _compose(doc: doc),
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('تعديل'),
                          ),
                        if (_canDeleteForEveryone(d))
                          OutlinedButton.icon(
                            onPressed: () => _deleteForEveryone(doc),
                            icon: const Icon(Icons.delete_sweep_outlined, color: Colors.red),
                            label: const Text('حذف لدى الجميع'),
                          ),
                        if (_canDelete(d))
                          OutlinedButton.icon(
                            onPressed: () => _delete(doc),
                            icon: const Icon(Icons.delete_outline, color: Colors.red),
                            label: Text(admin ? 'حذف التقرير' : supervisor && d['createdBy'] != user?.uid ? 'حذف التقرير الوارد' : 'حذف التقرير'),
                          ),
                        if (!_isHiddenForCurrentUser(d))
                          OutlinedButton.icon(
                            onPressed: () => _hideFromMyList(doc),
                            icon: const Icon(Icons.remove_circle_outline),
                            label: const Text('إزالة من قائمتي'),
                          ),
                      ],
                    ],
                  ),
                  if (supervisor &&
                      d['deletedForEveryone'] != true &&
                      d['createdByRole'] == 'security_officer' &&
                      d['status'] == 'submitted') ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _review(doc, false),
                            icon: const Icon(Icons.archive_outlined),
                            label: const Text('إبقاء داخليًا'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => _review(doc, true),
                            icon: const Icon(Icons.forward_to_inbox),
                            label: const Text('رفع للإدارة'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ])));
            })),
          ]);
        },
      )),
    ]),
  );
}
