import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../widgets/app_search_field.dart';
import '../widgets/internal_screen_app_bar.dart';

class StaffManagementScreen extends StatefulWidget {
  const StaffManagementScreen({super.key});
  @override
  State<StaffManagementScreen> createState() => _StaffManagementScreenState();
}

class _StaffManagementScreenState extends State<StaffManagementScreen> {
  String _searchTerm = '';
  String _roleFilter = 'all';
  String _shiftFilter = 'all';
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _staffStream;
  static const navy = Color(0xFF082B55);

  @override
  void initState() {
    super.initState();
    _staffStream = FirebaseFirestore.instance.collection('users').snapshots();
  }

  String _role(String value) => value == 'supervisor' ? 'مشرف' : value == 'admin' ? 'مسؤول النظام' : 'ضابط أمن';

  bool _isSwat(Map<String, dynamic> data) {
    final designation = [
      data['jobTitle'], data['position'], data['accountTitle'],
      data['displayRole'], data['specialization'], data['unit'],
    ].whereType<String>().join(' ').toLowerCase();
    return data['role'] == 'swat' ||
        data['isSwat'] == true ||
        data['swat'] == true ||
        designation.contains('سوات') ||
        designation.contains('swat');
  }
  String _status(String value) => value == 'active' ? 'نشط' : value == 'suspended' ? 'معلّق' : value == 'blocked' ? 'محظور' : value;
  Color _color(String value) => value == 'active' ? const Color(0xFF27865B) : value == 'suspended' ? const Color(0xFFB54708) : const Color(0xFFB42318);

  Future<void> _setStatus(BuildContext context, String uid, String name, String status) async {
    final yes = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
      title: const Text('تأكيد تغيير الحالة'),
      content: Text('تغيير حالة $name إلى «${_status(status)}»؟'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('تأكيد')),
      ],
    ));
    if (yes != true || !context.mounted) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).update({'status': status});
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم تحديث حالة $name.')));
    } on FirebaseException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.code == 'permission-denied'
          ? 'رفضت قواعد Firestore التعديل. انشر القواعد المحدّثة.'
          : 'تعذر تغيير الحالة (${e.code}).')));
    }
  }

  Future<void> _delete(BuildContext context, String uid, String name) async {
    final yes = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
      title: const Text('حذف ملف الموظف'),
      content: Text('سيُحذف ملف $name من Firestore ويُمنع من الدخول لغياب الملف. هذا لا يحذف حساب Firebase Authentication نفسه.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB42318)),
          onPressed: () => Navigator.pop(d, true), child: const Text('حذف الملف')),
      ],
    ));
    if (yes != true || !context.mounted) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).delete();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم حذف ملف $name.')));
    } on FirebaseException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.code == 'permission-denied'
          ? 'رفضت قواعد Firestore الحذف. انشر القواعد المحدّثة.'
          : 'تعذر حذف الملف (${e.code}).')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    return Scaffold(
      appBar: const InternalScreenAppBar(title: 'إدارة الموظفين'),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _staffStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('تعذر تحميل الموظفين. تحقق من صلاحيات الإدارة وقواعد Firestore.', textAlign: TextAlign.center),
          ));
          if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          final docs = (snapshot.data?.docs ?? []).where((d) {
            if (d.id == currentUid) return false;
            final data = d.data();
            final role = (data['role'] ?? '').toString();
            final shift = (data['currentShift'] ?? '').toString().toUpperCase();
            final isSupervisor = role == 'supervisor' || role == 'swat';
            final roleMatches = switch (_roleFilter) {
              'employees' => role == 'security_officer',
              'supervisors' => isSupervisor,
              'swat' => isSupervisor && _isSwat(data),
              _ => true,
            };
            final shiftMatches = _shiftFilter == 'all' || shift == _shiftFilter;
            if (!roleMatches || !shiftMatches) return false;
            return matchesSearchText(_searchTerm, [data['displayName'], data['phone'], data['email'], _role(data['role'] as String? ?? ''), _status(data['status'] as String? ?? ''), data['role'], data['status'], d.id]);
          }).toList()
            ..sort((a, b) => ((a.data()['displayName'] as String? ?? '').toLowerCase())
                .compareTo((b.data()['displayName'] as String? ?? '').toLowerCase()));
          return ListView(padding: const EdgeInsets.all(16), children: [
            Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(color: const Color(0xFFEAF5F5), borderRadius: BorderRadius.circular(15)),
              child: const Text('يمكنك تعليق الحساب أو حظره أو إعادة تفعيله. حذف الملف يمنع الدخول لكنه لا يحذف حساب Firebase Authentication.',
                style: TextStyle(color: navy, height: 1.6)),
            ),
            const SizedBox(height: 14),
            AppSearchField(hint: 'ابحث باسم الموظف أو الهاتف أو البريد أو الصفة...', onChanged: (v) => setState(() => _searchTerm = v)),
            const SizedBox(height: 12),
            const Text('تصفية الموظفين', style: TextStyle(color: navy, fontWeight: FontWeight.w800, fontSize: 14)),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _roleFilter,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'الفئة',
                prefixIcon: Icon(Icons.groups_2_outlined),
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              items: const [
                DropdownMenuItem(value: 'all', child: Text('جميع الفئات')),
                DropdownMenuItem(value: 'employees', child: Text('الموظفون')),
                DropdownMenuItem(value: 'supervisors', child: Text('المشرفون (بما فيهم سوات)')),
                DropdownMenuItem(value: 'swat', child: Text('سوات / SWAT')),
              ],
              onChanged: (value) => setState(() => _roleFilter = value ?? 'all'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _shiftFilter,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'الشفت',
                prefixIcon: Icon(Icons.schedule_rounded),
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              items: const [
                DropdownMenuItem(value: 'all', child: Text('جميع الشفتات')),
                DropdownMenuItem(value: 'A', child: Text('الشفت A')),
                DropdownMenuItem(value: 'B', child: Text('الشفت B')),
                DropdownMenuItem(value: 'C', child: Text('الشفت C')),
              ],
              onChanged: (value) => setState(() => _shiftFilter = value ?? 'all'),
            ),
            const SizedBox(height: 10),
            Text('عدد النتائج: ${docs.length}', style: const TextStyle(color: Color(0xFF637487), fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (docs.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(_searchTerm.isEmpty ? 'لا توجد ملفات موظفين أخرى.' : 'لا توجد نتائج مطابقة للبحث.', textAlign: TextAlign.center)),
            for (final doc in docs) ...[
              _StaffCard(
                data: doc.data(),
                role: _role(doc.data()['role'] as String? ?? ''),
                status: _status(doc.data()['status'] as String? ?? ''),
                tint: _color(doc.data()['status'] as String? ?? ''),
                onStatus: (value) => _setStatus(context, doc.id, doc.data()['displayName'] as String? ?? 'الموظف', value),
                onDelete: () => _delete(context, doc.id, doc.data()['displayName'] as String? ?? 'الموظف'),
              ),
              const SizedBox(height: 10),
            ],
          ]);
        },
      ),
    );
  }
}

class _StaffCard extends StatelessWidget {
  const _StaffCard({
    required this.data,
    required this.role,
    required this.status,
    required this.tint,
    required this.onStatus,
    required this.onDelete,
  });

  final Map<String, dynamic> data;
  final String role, status;
  final Color tint;
  final ValueChanged<String> onStatus;
  final VoidCallback onDelete;

  ImageProvider<Object>? _photoProvider(String photo) {
    if (photo.startsWith('data:image/')) {
      final comma = photo.indexOf(',');
      if (comma < 0) return null;
      try {
        return MemoryImage(base64Decode(photo.substring(comma + 1)));
      } catch (_) {
        return null;
      }
    }
    if (photo.startsWith('https://') || photo.startsWith('http://')) {
      return NetworkImage(photo);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final name = data['displayName'] as String? ?? 'بدون اسم';
    final phone = data['phone'] as String? ?? '';
    final email = data['email'] as String? ?? '';
    final roleValue = data['role'] as String? ?? '';
    final statusValue = data['status'] as String? ?? '';
    final photo = data['photoURL'] as String? ?? '';
    final photoProvider = _photoProvider(photo);
    const navy = Color(0xFF082B55);
    const muted = Color(0xFF637487);
    const teal = Color(0xFF159B91);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE1EAF0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D173653),
            blurRadius: 14,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: teal.withOpacity(.28), width: 1.5),
                  ),
                  child: CircleAvatar(
                    radius: 29,
                    backgroundColor: const Color(0xFFEAF5F5),
                    backgroundImage: photoProvider,
                    child: photoProvider == null
                        ? const Icon(Icons.person_rounded, color: teal, size: 30)
                        : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 1.3,
                          fontWeight: FontWeight.w900,
                          color: navy,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        role,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    color: tint.withOpacity(.09),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: tint.withOpacity(.18)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        status,
                        style: TextStyle(
                          color: tint,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (phone.isNotEmpty || email.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                decoration: BoxDecoration(
                  color: const Color(0xFFF6F9FC),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Column(
                  children: [
                    if (phone.isNotEmpty)
                      Row(
                        children: [
                          const Icon(Icons.phone_rounded, size: 18, color: teal),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              phone,
                              textDirection: TextDirection.ltr,
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: navy,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'الهاتف',
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                        ],
                      ),
                    if (phone.isNotEmpty && email.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Divider(height: 1, color: Color(0xFFE5EBF0)),
                      ),
                    if (email.isNotEmpty)
                      Row(
                        children: [
                          const Icon(Icons.email_outlined, size: 18, color: muted),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              email,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
            if (roleValue != 'admin') ...[
              const SizedBox(height: 15),
              const Divider(height: 1, color: Color(0xFFE8EDF1)),
              const SizedBox(height: 13),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                runSpacing: 9,
                spacing: 8,
                children: [
                  if (statusValue != 'active')
                    OutlinedButton.icon(
                      onPressed: () => onStatus('active'),
                      icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                      label: const Text('إعادة تفعيل'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF27865B),
                        side: const BorderSide(color: Color(0xFFB8DCCB)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                      ),
                    ),
                  if (statusValue != 'suspended')
                    OutlinedButton.icon(
                      onPressed: () => onStatus('suspended'),
                      icon: const Icon(Icons.pause_circle_outline_rounded, size: 18),
                      label: const Text('تعليق'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF9A6700),
                        side: const BorderSide(color: Color(0xFFE8D5A6)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                      ),
                    ),
                  if (statusValue != 'blocked')
                    OutlinedButton.icon(
                      onPressed: () => onStatus('blocked'),
                      icon: const Icon(Icons.block_rounded, size: 18),
                      label: const Text('حظر'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFB42318),
                        side: const BorderSide(color: Color(0xFFE8B9B5)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                      ),
                    ),
                  TextButton.icon(
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline_rounded, size: 19),
                    label: const Text('حذف الملف'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFB42318),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                      textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
