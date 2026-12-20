import 'dart:io';
import '../widgets/internal_screen_app_bar.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../widgets/official_hospital_header.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../widgets/app_search_field.dart';

/// تقارير المناوبة محلية فقط؛ لا تحفظ التقارير في Firestore ولا ترفع ملفات PDF.
class DutyReportsScreen extends StatefulWidget {
  const DutyReportsScreen({super.key, required this.userRole});
  final String userRole;
  @override
  State<DutyReportsScreen> createState() => _DutyReportsScreenState();
}

class _DutyReportsScreenState extends State<DutyReportsScreen> {
  static const navy = Color(0xFF082B55);
  static const teal = Color(0xFF12B8B0);
  bool get supervisor => widget.userRole == 'supervisor';
  bool get admin => widget.userRole == 'admin';
  String _archiveSearchTerm = '';

  String _typeLabel(String type) => switch (type) {
    'security_incident' => 'حادث أو ملاحظة أمنية',
    'shift_summary' => 'تقرير سير المناوبة',
    'technical_note' => 'ملاحظة فنية على موظف',
    'recommendation_positive' => 'توصية إيجابية / أداء متميز',
    'recommendation_concern' => 'ملاحظة مهنية سرية',
    _ => 'تقرير مناوبة',
  };
  String _priorityLabel(String value) => switch (value) {
    'urgent' => 'عاجل', 'important' => 'مهم', _ => 'عادي',
  };

  Future<Directory> _localReportDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/تقارير_المناوبة');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> _importReceivedPdf() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
        withData: false,
      );
      if (result == null || result.files.isEmpty) return;
      final sourcePath = result.files.single.path;
      if (sourcePath == null) {
        _message('تعذر الوصول إلى الملف المحدد. اختر الملف من التنزيلات.');
        return;
      }
      final source = File(sourcePath);
      if (!await source.exists()) {
        _message('الملف المحدد غير موجود.');
        return;
      }
      final dir = await _localReportDirectory();
      final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final safeName = result.files.single.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final destination = File('${dir.path}/وارد_${stamp}_$safeName');
      await source.copy(destination.path);
      if (!mounted) return;
      setState(() {});
      _message('تم حفظ نسخة محلية من التقرير الوارد. لم يُرفع الملف إلى أي خدمة سحابية.');
    } catch (_) {
      _message('تعذر استيراد الملف. تأكد أنه PDF ويمكن الوصول إليه من الهاتف.');
    }
  }

  Widget _buildLocalArchive() {
    return FutureBuilder<List<File>>(
      future: _readLocalReports(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(padding: EdgeInsets.all(18),
            child: Center(child: CircularProgressIndicator()));
        }
        final allFiles = snapshot.data ?? const <File>[];
        final files = allFiles.where((file) => matchesSearchText(_archiveSearchTerm, [file.uri.pathSegments.isEmpty ? file.path : file.uri.pathSegments.last])).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Expanded(child: Text('أرشيف التقارير',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: navy))),
            IconButton(tooltip: 'تحديث الأرشيف', onPressed: () => setState(() {}),
              icon: const Icon(Icons.refresh_rounded)),
          ]),
          if (allFiles.isNotEmpty) ...[
            AppSearchField(hint: 'ابحث باسم ملف التقرير...', onChanged: (v) => setState(() => _archiveSearchTerm = v)),
            const SizedBox(height: 10),
          ],
          if (files.isEmpty && allFiles.isEmpty)
            _info(Icons.folder_open_rounded, 'لا توجد ملفات محفوظة بعد',
              'بعد إنشاء تقرير أو استيراد PDF وارد سيظهر الملف هنا.')
          else if (files.isEmpty)
            _info(Icons.search_off_rounded, 'لا توجد ملفات مطابقة', 'جرّب البحث باسم آخر أو امسح عبارة البحث.')
          else
            ...files.map((file) => Container(
              margin: const EdgeInsets.only(bottom: 9),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFDCE5ED))),
              child: Row(children: [
                const Icon(Icons.picture_as_pdf_rounded, color: teal, size: 30),
                const SizedBox(width: 10),
                Expanded(child: Text(file.uri.pathSegments.isEmpty ? file.path : file.uri.pathSegments.last,
                  maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                IconButton(tooltip: 'تعديل بيانات التقرير وإعادة إنشاء PDF',
                  onPressed: () => _editSavedReport(file),
                  icon: const Icon(Icons.edit_outlined)),
                IconButton(tooltip: 'عرض PDF', onPressed: () => _previewPdf(file),
                  icon: const Icon(Icons.visibility_outlined)),
                IconButton(
                  tooltip: 'مشاركة الملف',
                  onPressed: () => Share.shareXFiles(
                    [XFile(file.path, mimeType: 'application/pdf')],
                    text: 'تقرير نظام زوار مستشفى الزرقاء الحكومي',
                  ),
                  icon: const Icon(Icons.share_outlined),
                ),
                IconButton(
                  tooltip: 'حذف النسخة من هذا الهاتف',
                  onPressed: () => _deleteLocalReport(file),
                  icon: const Icon(Icons.delete_outline_rounded, color: Colors.red),
                ),
              ]),
            )),
        ]);
      },
    );
  }

  Future<void> _deleteLocalReport(File file) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف نسخة التقرير؟'),
        content: const Text(
          'سيُحذف ملف PDF من هذا الهاتف فقط. إذا كانت هناك نسخة أُرسلت إلى المشرف أو الإدارة فلن تتأثر.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('حذف النسخة'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      if (await file.exists()) await file.delete();
      final metadata = File('${file.path}.json');
      if (await metadata.exists()) await metadata.delete();
      if (!mounted) return;
      setState(() {});
      _message('تم حذف نسخة التقرير من هذا الهاتف فقط.');
    } catch (_) {
      _message('تعذر حذف الملف. تحقق من صلاحيات الوصول إلى مساحة التطبيق.');
    }
  }


  Future<void> _editSavedReport(File file) async {
    final metadataFile = File('${file.path}.json');
    if (!await metadataFile.exists()) {
      _message('هذا PDF وارد أو قديم ولا توجد بياناته الأصلية القابلة للتعديل. يمكنك مشاركته أو حذفه محليًا.');
      return;
    }
    try {
      final data = jsonDecode(await metadataFile.readAsString()) as Map<String, dynamic>;
      final title = TextEditingController(text: (data['title'] ?? '').toString());
      final body = TextEditingController(text: (data['body'] ?? '').toString());
      final employee = TextEditingController(text: (data['employee'] ?? '').toString());
      final formKey = GlobalKey<FormState>();
      final shouldSave = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('تعديل بيانات التقرير'),
          content: SizedBox(
            width: 520,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(controller: title, decoration: const InputDecoration(labelText: 'عنوان التقرير'),
                      validator: (v) => v == null || v.trim().length < 4 ? 'أدخل عنوانًا واضحًا' : null),
                    const SizedBox(height: 12),
                    TextFormField(controller: employee, decoration: const InputDecoration(labelText: 'الموظف المعني (اختياري)')),
                    const SizedBox(height: 12),
                    TextFormField(controller: body, minLines: 4, maxLines: 9,
                      decoration: const InputDecoration(labelText: 'تفاصيل التقرير'),
                      validator: (v) => v == null || v.trim().length < 10 ? 'أضف تفاصيل كافية' : null),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(dialogContext, true);
            }, child: const Text('حفظ وإعادة إنشاء PDF')),
          ],
        ),
      );
      if (shouldSave != true) {
        title.dispose(); body.dispose(); employee.dispose();
        return;
      }
      final createdAt = DateTime.tryParse((data['createdAt'] ?? '').toString()) ?? DateTime.now();
      final role = (data['role'] ?? 'officer').toString();
      final bytes = await _makePdf(
        title: title.text.trim(),
        body: body.text.trim(),
        employee: employee.text.trim(),
        creatorName: (data['creatorName'] ?? 'غير مسجل').toString(),
        creatorPhone: (data['creatorPhone'] ?? 'غير مسجل').toString(),
        type: (data['type'] ?? 'security_incident').toString(),
        priority: (data['priority'] ?? 'normal').toString(),
        destination: (data['destination'] ?? 'internal').toString(),
        createdAt: createdAt,
        id: (data['id'] ?? '').toString(),
        reportWasSupervisor: role == 'supervisor',
      );
      await file.writeAsBytes(bytes, flush: true);
      data['title'] = title.text.trim();
      data['body'] = body.text.trim();
      data['employee'] = employee.text.trim();
      data['updatedAt'] = DateTime.now().toIso8601String();
      await metadataFile.writeAsString(jsonEncode(data), flush: true);
      title.dispose(); body.dispose(); employee.dispose();
      if (mounted) {
        setState(() {});
        _message('تم تحديث بيانات التقرير وإعادة إنشاء ملف PDF محليًا.');
      }
    } catch (_) {
      _message('تعذر تعديل التقرير. لم يتم تغيير أي بيانات في السحابة.');
    }
  }

  Future<List<File>> _readLocalReports() async {
    final dutyDir = await _localReportDirectory();
    final appDir = await getApplicationDocumentsDirectory();
    final caseDir = Directory('${appDir.path}/تقارير_الحالات_المحلية');
    final files = <File>[];
    for (final dir in [dutyDir, caseDir]) {
      if (!await dir.exists()) continue;
      final entities = await dir.list().toList();
      files.addAll(entities.whereType<File>()
        .where((file) => file.path.toLowerCase().endsWith('.pdf')));
    }
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return files;
  }

  Future<void> _previewPdf(File file) async {
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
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
    ));
  }

  Future<void> _createReport() async {
    final formKey = GlobalKey<FormState>();
    final title = TextEditingController();
    final body = TextEditingController();
    final employee = TextEditingController();
    String type = supervisor ? 'shift_summary' : 'security_incident';
    String priority = 'normal';
    String destination = 'internal';
    bool busy = false;

    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(builder: (context, refresh) => Padding(
        padding: EdgeInsets.fromLTRB(18, 20, 18, MediaQuery.of(context).viewInsets.bottom + 18),
        child: Form(key: formKey, child: SingleChildScrollView(child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(supervisor ? 'إنشاء تقرير مشرف المناوبة' : 'إعداد تقرير ضابط الأمن',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: navy)),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: type, decoration: const InputDecoration(labelText: 'نوع التقرير'),
              items: [
                const DropdownMenuItem(value: 'security_incident', child: Text('حادث أو ملاحظة أمنية')),
                const DropdownMenuItem(value: 'shift_summary', child: Text('تقرير سير المناوبة')),
                if (supervisor) ...[
                  const DropdownMenuItem(value: 'technical_note', child: Text('ملاحظة فنية على موظف')),
                  const DropdownMenuItem(value: 'recommendation_positive', child: Text('توصية إيجابية / أداء متميز')),
                  const DropdownMenuItem(value: 'recommendation_concern', child: Text('ملاحظة مهنية سرية')),
                ],
              ],
              onChanged: (v) { if (v != null) refresh(() => type = v); }),
            const SizedBox(height: 12),
            TextFormField(controller: title, decoration: const InputDecoration(labelText: 'عنوان التقرير'),
              validator: (v) => v == null || v.trim().length < 4 ? 'أدخل عنوانًا واضحًا' : null),
            if (supervisor && (type == 'technical_note' || type.startsWith('recommendation_'))) ...[
              const SizedBox(height: 12),
              TextFormField(controller: employee, decoration: const InputDecoration(labelText: 'اسم موظف الأمن'),
                validator: (v) => v == null || v.trim().isEmpty ? 'أدخل اسم الموظف المعني' : null),
            ],
            const SizedBox(height: 12),
            TextFormField(controller: body, minLines: 4, maxLines: 8,
              decoration: const InputDecoration(labelText: 'التفاصيل والوقائع والإجراء أو التوصية', alignLabelWithHint: true),
              validator: (v) => v == null || v.trim().length < 10 ? 'أضف تفاصيل كافية' : null),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: priority, decoration: const InputDecoration(labelText: 'درجة الأهمية'),
              items: const [
                DropdownMenuItem(value: 'normal', child: Text('عادي')),
                DropdownMenuItem(value: 'important', child: Text('مهم')),
                DropdownMenuItem(value: 'urgent', child: Text('عاجل')),
              ], onChanged: (v) { if (v != null) refresh(() => priority = v); }),
            if (supervisor) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: destination, decoration: const InputDecoration(labelText: 'جهة التقرير'),
                items: const [
                  DropdownMenuItem(value: 'internal', child: Text('داخلي للمتابعة — لا يُرسل للإدارة')),
                  DropdownMenuItem(value: 'admin', child: Text('اختيار التقرير لرفعه إلى الإدارة')),
                ], onChanged: (v) { if (v != null) refresh(() => destination = v); }),
              const SizedBox(height: 6),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: busy ? null : () async {
                if (!formKey.currentState!.validate()) return;
                refresh(() => busy = true);
                try {
                  final now = DateTime.now();
                  final id = DateFormat('yyyyMMdd_HHmmss').format(now);
                  final user = FirebaseAuth.instance.currentUser;
                  var creatorName = user?.displayName?.trim() ?? '';
                  var creatorPhone = '';
                  if (user != null) {
                    final profile = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
                    final data = profile.data() ?? <String, dynamic>{};
                    final storedName = (data['displayName'] as String? ?? '').trim();
                    if (storedName.isNotEmpty) creatorName = storedName;
                    creatorPhone = (data['phone'] as String? ?? '').trim();
                  }
                  if (creatorName.isEmpty) creatorName = 'غير مسجل';
                  if (creatorPhone.isEmpty) creatorPhone = 'غير مسجل';
                  final bytes = await _makePdf(title: title.text.trim(), body: body.text.trim(),
                    employee: employee.text.trim(), creatorName: creatorName, creatorPhone: creatorPhone,
                    type: type, priority: priority, destination: destination, createdAt: now, id: id);
                  final appDir = await getApplicationDocumentsDirectory();
                  final dir = Directory('${appDir.path}/تقارير_المناوبة');
                  if (!await dir.exists()) await dir.create(recursive: true);
                  final file = File('${dir.path}/duty_report_$id.pdf');
                  await file.writeAsBytes(bytes, flush: true);
                  await File('${file.path}.json').writeAsString(jsonEncode({
                    'title': title.text.trim(),
                    'body': body.text.trim(),
                    'employee': employee.text.trim(),
                    'creatorName': creatorName,
                    'creatorPhone': creatorPhone,
                    'type': type,
                    'priority': priority,
                    'destination': destination,
                    'createdAt': now.toIso8601String(),
                    'id': id,
                    'role': supervisor ? 'supervisor' : 'officer',
                  }), flush: true);
                  if (!mounted) return;
                  Navigator.of(sheetContext).pop();
                  _showSaved(file: file, title: title.text.trim(), type: type,
                    priority: priority, destination: destination, id: id);
                } catch (_) {
                  refresh(() => busy = false);
                  _message('تعذر إنشاء PDF. حاول مرة أخرى.');
                }
              },
              icon: const Icon(Icons.picture_as_pdf_rounded),
              label: Text(busy ? 'جارٍ إنشاء التقرير...' : 'إنشاء وحفظ PDF على الهاتف'),
              style: FilledButton.styleFrom(backgroundColor: teal, foregroundColor: Colors.white)),
          ],
        ))),
      )),
    );
    title.dispose(); body.dispose(); employee.dispose();
  }

  Future<List<int>> _makePdf({
    required String title, required String body, required String employee,
    required String creatorName, required String creatorPhone,
    required String type, required String priority, required String destination,
    required DateTime createdAt, required String id,
    bool? reportWasSupervisor,
  }) async {
    final regular = await PdfGoogleFonts.cairoRegular();
    final bold = await PdfGoogleFonts.cairoBold();
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      theme: pw.ThemeData.withFont(base: regular, bold: bold), pageFormat: PdfPageFormat.a4,
      build: (_) => [pw.Directionality(textDirection: pw.TextDirection.rtl, child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          pw.Text('مستشفى الزرقاء الحكومي', style: pw.TextStyle(font: bold, fontSize: 20)),
          pw.Text('الصخرة للخدمات والاستشارات الأمنية — Rock', style: pw.TextStyle(font: bold, fontSize: 12)),
          pw.Text((reportWasSupervisor ?? supervisor) ? 'تقرير مشرف المناوبة' : 'تقرير ضابط الأمن',
            style: pw.TextStyle(font: bold, fontSize: 15)),
          pw.Divider(),
          pw.SizedBox(height: 8),
          pw.Text('عنوان التقرير: $title', style: pw.TextStyle(font: bold, fontSize: 14)),
          pw.Text('نوع التقرير: ${_typeLabel(type)}'),
          pw.Text('الأهمية: ${_priorityLabel(priority)}'),
          pw.Text('التاريخ: ${DateFormat('yyyy/MM/dd HH:mm', 'en').format(createdAt)}'),
          pw.Text('اسم معدّ التقرير: $creatorName'),
          pw.Text('رقم هاتف معدّ التقرير: $creatorPhone'),
          if (employee.isNotEmpty) pw.Text('الموظف المعني: $employee'),
          pw.Text('الجهة: ${supervisor && destination == 'admin' ? 'الإدارة' : 'داخلي / مشرف المناوبة'}'),
          pw.SizedBox(height: 14),
          pw.Text('التفاصيل:', style: pw.TextStyle(font: bold)),
          pw.SizedBox(height: 6),
          pw.Text(body, style: const pw.TextStyle(fontSize: 12, lineSpacing: 4)),
          pw.SizedBox(height: 24), pw.Divider(),
          pw.Text('الرقم المرجعي المحلي: $id', style: const pw.TextStyle(fontSize: 9)),
          pw.Text('حُفظ الملف محليًا؛ لا يكتمل الإرسال إلا بعد مشاركته يدويًا.',
            style: const pw.TextStyle(fontSize: 9)),
        ],
      ))],
    ));
    return doc.save();
  }

  Future<void> _showSaved({
    required File file, required String title, required String type,
    required String priority, required String destination, required String id,
  }) async {
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('تم حفظ التقرير على الهاتف'),
      content: const Text('تم حفظ التقرير بنجاح.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('لاحقًا')),
        FilledButton.icon(
          onPressed: () async {
            Navigator.pop(dialogContext);
            await Share.shareXFiles([XFile(file.path, mimeType: 'application/pdf')],
              text: 'تقرير منظومة زوار مستشفى الزرقاء الحكومي: $title');
          },
          icon: const Icon(Icons.share_rounded), label: const Text('مشاركة ملف PDF')),
      ],
    ));
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: InternalScreenAppBar(title: supervisor ? 'إشراف المناوبة والتقارير'
        : admin ? 'التقارير الواردة للإدارة' : 'تقارير موظف الأمن'),
      floatingActionButton: admin ? null : FloatingActionButton.extended(
        onPressed: _createReport, backgroundColor: teal, foregroundColor: Colors.white,
        icon: const Icon(Icons.note_add_outlined),
        label: Text(supervisor ? 'إنشاء تقرير مشرف' : 'إعداد تقرير المناوبة')),
      body: ListView(padding: const EdgeInsets.fromLTRB(18, 18, 18, 110), children: [
        const OfficialHospitalHeader(),
        OutlinedButton.icon(
          onPressed: _importReceivedPdf,
          icon: const Icon(Icons.file_open_rounded),
          label: Text(admin
            ? 'حفظ تقرير وارد في الأرشيف المحلي'
            : 'استيراد PDF وارد من ضابط الأمن أو واتساب'),
        ),
        const SizedBox(height: 18),
        _buildLocalArchive(),
      ]),
    );
  }

  Widget _info(IconData icon, String title, String subtitle) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFDCE5ED))),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(width: 42, height: 42,
        decoration: BoxDecoration(color: teal.withOpacity(.10), borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, color: teal)),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold, color: navy)),
        const SizedBox(height: 5),
        Text(subtitle, style: const TextStyle(color: Colors.black54, height: 1.5, fontSize: 12)),
      ])),
    ]),
  );
}
