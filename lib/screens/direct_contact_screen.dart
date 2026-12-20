import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'staff_messages_screen.dart';

/// دليل التواصل المباشر بين الموظفين النشطين.
class DirectContactScreen extends StatefulWidget {
  const DirectContactScreen({super.key, this.userRole = 'security_officer'});
  final String userRole;

  @override
  State<DirectContactScreen> createState() => _DirectContactScreenState();
}

class _DirectContactScreenState extends State<DirectContactScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _staffStream;

  String _selectedGroup = 'all';
  String _selectedShift = 'all';

  static const _navy = Color(0xFF082B55);
  static const _teal = Color(0xFF12B8B0);
  static const _muted = Color(0xFF64788C);
  static const _line = Color(0xFFE3EAF1);

  @override
  void initState() {
    super.initState();
    _staffStream = FirebaseFirestore.instance
        .collection('users')
        .where('status', isEqualTo: 'active')
        .snapshots();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  // توحيد النص العربي والأرقام لتكون نتائج البحث متسامحة مع اختلاف الكتابة.
  String normalizeSearchText(String value) {
    var normalized = value.toLowerCase().trim();
    normalized = normalized
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه');

    const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
    const persianDigits = '۰۱۲۳۴۵۶۷۸۹';
    const westernDigits = '0123456789';
    for (var i = 0; i < 10; i++) {
      normalized = normalized
          .replaceAll(arabicDigits[i], westernDigits[i])
          .replaceAll(persianDigits[i], westernDigits[i]);
    }
    return normalized.replaceAll(RegExp(r'\\s+'), ' ');
  }

  bool matchesSearchText(String query, List<Object?> values) {
    if (query.isEmpty) return true;
    final searchableText = normalizeSearchText(
      values.where((value) => value != null).join(' '),
    );
    return query.split(' ').where((part) => part.isNotEmpty).every(
          searchableText.contains,
        );
  }

  String _roleLabel(String role) {
    switch (role) {
      case 'admin':
        return 'مسؤول الإدارة';
      case 'supervisor':
        return 'مشرف';
      case 'security_officer':
        return 'ضابط أمن';
      default:
        return 'موظف';
    }
  }

  String _phoneDigits(String value) =>
      value.replaceAll(RegExp(r'[^0-9+]'), '').replaceAll('+', '');

  String? _whatsAppNumber(String value) {
    var digits = _phoneDigits(value).replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('00')) digits = digits.substring(2);
    // أرقام الأردن المحلية: 07xxxxxxxx تتحول إلى 9627xxxxxxxx.
    if (digits.startsWith('0') && digits.length == 10) {
      digits = '962' + digits.substring(1);
    } else if (digits.startsWith('7') && digits.length == 9) {
      digits = '962' + digits;
    }
    if (digits.length < 8 || digits.length > 15) return null;
    return digits;
  }

  Future<void> _openPhone(BuildContext context, String phone) async {
    final digits = _phoneDigits(phone);
    if (digits.replaceAll(RegExp(r'\D'), '').length < 8) {
      _message(context, 'رقم الهاتف غير مكتمل. يرجى تحديثه من «حسابي».');
      return;
    }
    final uri = Uri(scheme: 'tel', path: digits);
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        _message(context, 'تعذر فتح تطبيق الاتصال على هذا الجهاز.');
      }
    } catch (_) {
      if (context.mounted) _message(context, 'تعذر فتح تطبيق الاتصال.');
    }
  }

  Future<void> _openWhatsApp(BuildContext context, String phone) async {
    final number = _whatsAppNumber(phone);
    if (number == null) {
      _message(context, 'رقم الهاتف غير صالح لواتساب. حدّثه من «حسابي».');
      return;
    }
    final uri = Uri.https('wa.me', '/$number');
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        _message(context, 'تعذر فتح واتساب. تأكد من تثبيته أو جرّب الاتصال.');
      }
    } catch (_) {
      if (context.mounted) _message(context, 'تعذر فتح واتساب.');
    }
  }

  void _message(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  ImageProvider<Object>? _photoProvider(String photo) {
    if (photo.startsWith('data:image/')) {
      final comma = photo.indexOf(',');
      if (comma > 0) {
        try {
          return MemoryImage(base64Decode(photo.substring(comma + 1)));
        } catch (_) {
          return null;
        }
      }
    } else if (photo.startsWith('http://') || photo.startsWith('https://')) {
      return NetworkImage(photo);
    } else if (photo.startsWith('/') && File(photo).existsSync()) {
      return FileImage(File(photo));
    }
    return null;
  }

  Widget _filterChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      visualDensity: const VisualDensity(horizontal: -3, vertical: -3),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      labelStyle: TextStyle(
        color: selected ? Colors.white : _muted,
        fontSize: 11,
        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
      ),
      selectedColor: _navy,
      backgroundColor: const Color(0xFFF1F5F9),
      side: BorderSide(color: selected ? _navy : _line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 0),
    );
  }

  Widget _actionButton({
    required String tooltip,
    required IconData icon,
    required Color foreground,
    required VoidCallback? onPressed,
  }) {
    return SizedBox(
      width: 36,
      height: 36,
      child: IconButton.filledTonal(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        style: IconButton.styleFrom(
          foregroundColor: foreground,
          backgroundColor: foreground.withValues(alpha: 0.10),
          disabledForegroundColor: const Color(0xFFADB8C3),
          disabledBackgroundColor: const Color(0xFFF1F3F5),
          padding: EdgeInsets.zero,
          minimumSize: const Size(36, 36),
          maximumSize: const Size(36, 36),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    );
  }

  Widget _staffTile(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    final name = (data['displayName'] ?? '').toString().trim();
    final role = (data['role'] ?? '').toString();
    final phone = (data['phone'] ?? '').toString().trim();
    final shift = (data['currentShift'] ?? '').toString().trim();
    final photo = (data['photoURL'] ?? '').toString().trim();
    final photoProvider = _photoProvider(photo);
    final hasPhone = phone.replaceAll(RegExp(r'\D'), '').length >= 8;
    final shownName = name.isEmpty ? 'موظف بدون اسم' : name;
    final shiftLabel = shift.isEmpty ? 'الشفت غير محدد' : 'الشفت ' + shift;

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsetsDirectional.fromSTEB(9, 8, 10, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _line),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 29,
            backgroundColor: const Color(0xFFEAF0F6),
            backgroundImage: photoProvider,
            child: photoProvider == null
                ? Icon(
                    role == 'admin'
                        ? Icons.admin_panel_settings_rounded
                        : role == 'supervisor'
                            ? Icons.supervisor_account_rounded
                            : Icons.security_rounded,
                    color: _teal,
                    size: 27,
                  )
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  shownName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _navy,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        _roleLabel(role),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _muted, fontSize: 10),
                      ),
                    ),
                    if (role != 'admin') ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(Icons.circle, size: 3, color: Color(0xFF9AA8B6)),
                      ),
                      Flexible(
                        child: Text(
                          shiftLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _muted, fontSize: 10),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  phone.isEmpty ? 'لا يوجد رقم هاتف' : phone,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    color: hasPhone ? const Color(0xFF40566B) : const Color(0xFFB45A52),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 5),
          _actionButton(
            tooltip: 'اتصال',
            icon: Icons.call_rounded,
            foreground: const Color(0xFF16865B),
            onPressed: hasPhone ? () => _openPhone(context, phone) : null,
          ),
          const SizedBox(width: 5),
          _actionButton(
            tooltip: 'واتساب',
            icon: Icons.chat_rounded,
            foreground: const Color(0xFF218C55),
            onPressed: hasPhone ? () => _openWhatsApp(context, phone) : null,
          ),
          if (widget.userRole == 'admin') ...[
            const SizedBox(width: 5),
            _actionButton(
              tooltip: 'رسالة داخلية',
              icon: Icons.send_rounded,
              foreground: _navy,
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => StaffMessagesScreen(
                      userRole: widget.userRole,
                      openComposerOnStart: true,
                      initialRecipientUid: doc.id,
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        toolbarHeight: 78,
        backgroundColor: const Color(0xFFF7F9FC),
        foregroundColor: const Color(0xFF183B5B),
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        title: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'تواصل مباشر',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFF183B5B),
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 3),
            Text(
              'موظفو شركة الصخرة للخدمات والاستشارات الأمنية',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFF78899A),
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
            ),
            Text(
              'مستشفى الزرقاء الحكومي الجديد',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFF78899A),
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _staffStream,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'تعذر تحميل دليل التواصل. تأكد من اتصال الإنترنت وصلاحيات الحساب.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }

            final query = normalizeSearchText(_searchController.text);
            final staff = (snapshot.data?.docs ?? []).where((doc) {
              final data = doc.data();
              final role = (data['role'] ?? '').toString();
              final shift = (data['currentShift'] ?? '').toString().trim().toUpperCase();
              final matchesGroup = _selectedGroup == 'all' || role == 'supervisor';
              final matchesShift = _selectedShift == 'all' || shift == _selectedShift;
              return doc.id != currentUid &&
                  data['status'] == 'active' &&
                  ['admin', 'supervisor', 'security_officer'].contains(role) &&
                  matchesGroup &&
                  matchesShift &&
                  matchesSearchText(query, [
                    data['displayName'],
                    data['phone'],
                    data['email'],
                    data['role'],
                    data['currentShift'],
                  ]);
            }).toList()
              ..sort((a, b) {
                final aName = (a.data()['displayName'] ?? '').toString();
                final bName = (b.data()['displayName'] ?? '').toString();
                return aName.compareTo(bName);
              });

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _searchController,
                        focusNode: _searchFocusNode,
                        textInputAction: TextInputAction.search,
                        style: const TextStyle(color: _navy, fontSize: 13),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'ابحث بالاسم أو رقم الهاتف...',
                          hintStyle: const TextStyle(color: _muted, fontSize: 12),
                          prefixIcon: const Icon(Icons.search_rounded, size: 20),
                          prefixIconColor: _muted,
                          suffixIcon: _searchController.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'مسح البحث',
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() {});
                                  },
                                ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          filled: true,
                          fillColor: const Color(0xFFF5F7FA),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: _line),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: _line),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: _teal, width: 1.3),
                          ),
                        ),
                      ),
                      const SizedBox(height: 9),
                      Row(
                        children: [
                          const Text('عرض:', style: TextStyle(color: _muted, fontSize: 11, fontWeight: FontWeight.w700)),
                          const SizedBox(width: 7),
                          _filterChip(
                            label: 'جميع الموظفين',
                            selected: _selectedGroup == 'all',
                            onTap: () => setState(() => _selectedGroup = 'all'),
                          ),
                          const SizedBox(width: 5),
                          _filterChip(
                            label: 'جميع المشرفين',
                            selected: _selectedGroup == 'supervisors',
                            onTap: () => setState(() => _selectedGroup = 'supervisors'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Text('الشفت:', style: TextStyle(color: _muted, fontSize: 11, fontWeight: FontWeight.w700)),
                          const SizedBox(width: 7),
                          _filterChip(
                            label: 'الكل',
                            selected: _selectedShift == 'all',
                            onTap: () => setState(() => _selectedShift = 'all'),
                          ),
                          const SizedBox(width: 5),
                          ...['A', 'B', 'C'].map(
                            (shift) => Padding(
                              padding: const EdgeInsetsDirectional.only(end: 5),
                              child: _filterChip(
                                label: shift,
                                selected: _selectedShift == shift,
                                onTap: () => setState(() => _selectedShift = shift),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          const Text('الموظفون', style: TextStyle(color: _navy, fontSize: 12, fontWeight: FontWeight.w800)),
                          const Spacer(),
                          Text(staff.length.toString() + ' نتيجة', style: const TextStyle(color: _muted, fontSize: 10)),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: staff.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.contacts_outlined, size: 40, color: Colors.blueGrey),
                                SizedBox(height: 9),
                                Text('لا توجد نتائج مطابقة.', style: TextStyle(color: _muted, fontSize: 13)),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 3, 12, 12),
                          itemCount: staff.length,
                          itemBuilder: (context, index) => _staffTile(staff[index]),
                        ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(10, 2, 10, 7),
                  child: Text(
                    'لتحديث رقم هاتفك، افتح «حسابي».',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF8795A3), fontSize: 10),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
