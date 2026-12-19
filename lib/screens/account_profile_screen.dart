import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'auth_screen.dart';
import 'package:image/image.dart' as img;
import 'founder_screen.dart';

/// ملف الحساب: يسمح بتعديل البيانات الشخصية فقط، ولا يتيح تغيير الدور أو حالة الحساب.
class AccountProfileScreen extends StatefulWidget {
  const AccountProfileScreen({super.key});

  @override
  State<AccountProfileScreen> createState() => _AccountProfileScreenState();
}

class _AccountProfileScreenState extends State<AccountProfileScreen> {
  static const _navy = Color(0xFF082B55);
  static const _secureStorage = FlutterSecureStorage();
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _photoUrl = TextEditingController();
  final _emailController = TextEditingController();
  final _newPassword = TextEditingController();
  final _currentPassword = TextEditingController();
  final _adminPin = TextEditingController();
  final _adminPinConfirm = TextEditingController();
  final _pin = TextEditingController();
  final _pinConfirm = TextEditingController();
  bool _loading = true;
  bool _editingProfile = false;
  bool _saving = false;
  bool _hasPin = false;
  bool _hasAdminPin = false;
  String _email = '';
  String _savedPhone = '';
  String _savedPhoto = '';
  String _savedName = '';
  String _role = '';
  String _currentShift = 'A';
  String _savedShift = 'A';

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _photoUrl.dispose();
    _emailController.dispose();
    _newPassword.dispose();
    _currentPassword.dispose();
    _adminPin.dispose();
    _adminPinConfirm.dispose();
    _pin.dispose();
    _pinConfirm.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final snapshot = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      final data = snapshot.data() ?? <String, dynamic>{};
      _name.text = (data['displayName'] as String? ?? user.displayName ?? '').trim();
      _savedName = _name.text;
      _currentShift = (data['currentShift'] ?? 'A').toString();
      if (!['A', 'B', 'C'].contains(_currentShift)) _currentShift = 'A';
      _savedShift = _currentShift;
      _phone.text = (data['phone'] as String? ?? '').trim();
      _savedPhone = _phone.text;
      final localPhoto = await _secureStorage.read(
        key: 'hospital_visitor_photo_path_' + user.uid,
      );
      _hasPin = await _secureStorage.read(
        key: 'hospital_visitor_pin_' + user.uid,
      ) != null;
      _hasAdminPin = await _secureStorage.read(
        key: 'hospital_visitor_admin_pin_' + user.uid,
      ) != null;
      _photoUrl.text = localPhoto != null && await File(localPhoto).exists()
          ? localPhoto
          : (data['photoURL'] as String? ?? '').trim();
      _savedPhoto = _photoUrl.text;
      _email = (user.email ?? data['email'] as String? ?? '').trim();
      _emailController.text = _email;
      _role = data['role'] as String? ?? '';
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر تحميل بيانات الحساب. تحقق من الاتصال وصلاحيات Firestore.')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static const int _maxSharedPhotoBytes = 400 * 1024;

  String _sharedPhotoData(File file) {
    final sourceBytes = file.readAsBytesSync();
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) {
      throw const FormatException('تعذر قراءة الصورة. اختر صورة JPG أو PNG أو WebP.');
    }

    // تصغير الصور الكبيرة وضغطها قبل حفظها في ملف الموظف، لتبقى ضمن
    // حد Firestore دون الحاجة إلى Firebase Storage أو خدمة صور خارجية.
    var resized = img.copyResize(
      decoded,
      width: decoded.width >= decoded.height ? 512 : null,
      height: decoded.height > decoded.width ? 512 : null,
    );
    var bytes = img.encodeJpg(resized, quality: 78);
    if (bytes.length > _maxSharedPhotoBytes) {
      resized = img.copyResize(
        decoded,
        width: decoded.width >= decoded.height ? 384 : null,
        height: decoded.height > decoded.width ? 384 : null,
      );
      bytes = img.encodeJpg(resized, quality: 60);
    }
    if (bytes.length > _maxSharedPhotoBytes) {
      throw const FormatException('تعذر ضغط الصورة إلى الحجم المناسب');
    }
    return 'data:image/jpeg;base64,${base64Encode(bytes)}';
  }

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
    if (photo.startsWith('http://') || photo.startsWith('https://')) {
      return NetworkImage(photo);
    }
    if (photo.startsWith('/') && File(photo).existsSync()) {
      return FileImage(File(photo));
    }
    return null;
  }

  Future<void> _pickPhoto() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
      );
      if (picked == null || picked.files.single.path == null) return;
      final source = File(picked.files.single.path!);
      final dataUri = _sharedPhotoData(source);
      if (!mounted) return;
      setState(() => _photoUrl.text = dataUri);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تجهيز الصورة للمشاركة مع الإدارة. اضغط «حفظ بيانات الحساب» لنشرها في ملفك.')),
      );
    } on FormatException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر تجهيز الصورة بالحجم المناسب. اختر صورة JPG أو PNG أو WebP أخرى وحاول مجددًا.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر اختيار الصورة. حاول مجددًا.')),
        );
      }
    }
  }

  void _removePhoto() {
    setState(() => _photoUrl.clear());
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم تحديد حذف الصورة. اضغط «حفظ بيانات الحساب» لتثبيت التغيير.')),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final user = FirebaseAuth.instance.currentUser;
    final isStaff = _role == 'security_officer' || _role == 'supervisor';
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    var photo = _photoUrl.text.trim();
    if (photo.startsWith('/') && await File(photo).exists()) {
      photo = _sharedPhotoData(File(photo));
    }
    if (user == null ||
        (name == _savedName &&
            phone == _savedPhone &&
            (!isStaff || _currentShift == _savedShift))) {
      return;
    }
    setState(() => _saving = true);
    try {
      // Send the complete required profile fields for admins and staff.
      await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
        'displayName': name,
        'phone': phone,
        'photoURL': photo,
        if (isStaff) 'currentShift': _currentShift,
        if (isStaff) 'profileCompleted': true,
      });
      await user.updateDisplayName(name);
      _savedName = name;
      _savedPhone = phone;
      _savedPhoto = photo;
      if (mounted) setState(() => _photoUrl.text = photo);
      _savedShift = _currentShift;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ بيانات الحساب بنجاح.')),
      );
    } on FirebaseException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر حفظ بيانات الحساب (' + error.code + ').')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر حفظ بيانات الحساب. حاول مجددًا.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _confirmAdminPin() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || !_hasAdminPin) return true;
    final saved = await _secureStorage.read(
      key: 'hospital_visitor_admin_pin_' + user.uid,
    );
    if (saved == null) return true;
    final controller = TextEditingController();
    final entered = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد إجراء إداري'),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(5),
          ],
          decoration: const InputDecoration(labelText: 'رمز الإدارة (5 أرقام)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text == saved),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (entered != true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رمز الإدارة غير صحيح أو تم إلغاء العملية.')),
      );
    }
    return entered == true;
  }

  Future<void> _savePhoto() async {
    if (!await _confirmAdminPin()) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    setState(() => _saving = true);
    try {
      var photo = _photoUrl.text.trim();
      if (photo.startsWith('/') && await File(photo).exists()) {
        photo = _sharedPhotoData(File(photo));
      }
      await FirebaseFirestore.instance.collection('users').doc(user.uid).update({'photoURL': photo});
      await _secureStorage.delete(key: 'hospital_visitor_photo_path_' + user.uid);
      _savedPhoto = photo;
      if (mounted) setState(() => _photoUrl.text = photo);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ الصورة الشخصية.')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر حفظ الصورة الشخصية.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<User> _reauthenticateAdmin() async {
    final user = FirebaseAuth.instance.currentUser;
    final password = _currentPassword.text;
    if (user == null || user.email == null || password.isEmpty) {
      throw FirebaseAuthException(code: 'requires-recent-login');
    }
    final credential = EmailAuthProvider.credential(email: user.email!, password: password);
    await user.reauthenticateWithCredential(credential);
    return user;
  }

  Future<void> _saveEmail() async {
    if (!await _confirmAdminPin()) return;
    final email = _emailController.text.trim();
    if (email.isEmpty || !RegExp(r'^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$').hasMatch(email)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل بريدًا إلكترونيًا صحيحًا.')),
      );
      return;
    }
    if (email == _email) return;
    setState(() => _saving = true);
    try {
      final user = await _reauthenticateAdmin();
      await user.verifyBeforeUpdateEmail(email);
      _currentPassword.clear();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أرسلنا رسالة تحقق إلى البريد الجديد. أكمل التحقق لتأكيد تغييره.')),
      );
    } on FirebaseAuthException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.code == 'wrong-password'
            ? 'كلمة المرور الحالية غير صحيحة.'
            : 'تعذر تحديث البريد الإلكتروني (${error.code}).')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر تحديث البريد الإلكتروني.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _savePassword() async {
    if (!await _confirmAdminPin()) return;
    if (_newPassword.text.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('كلمة المرور الجديدة يجب أن تكون 6 أحرف أو أرقام على الأقل.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final user = await _reauthenticateAdmin();
      await user.updatePassword(_newPassword.text);
      _newPassword.clear();
      _currentPassword.clear();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تحديث كلمة المرور.')),
      );
    } on FirebaseAuthException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.code == 'wrong-password'
            ? 'كلمة المرور الحالية غير صحيحة.'
            : 'تعذر تحديث كلمة المرور (${error.code}).')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر تحديث كلمة المرور.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveAdminPin() async {
    final pin = _adminPin.text.trim();
    if (!RegExp(r'^[0-9]{5}$').hasMatch(pin)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رمز الإدارة يجب أن يتكون من 5 أرقام بالضبط.')),
      );
      return;
    }
    if (pin != _adminPinConfirm.text.trim()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رمزا الإدارة غير متطابقين.')),
      );
      return;
    }
    if (_hasAdminPin && !await _confirmAdminPin()) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    setState(() => _saving = true);
    try {
      await _secureStorage.write(
        key: 'hospital_visitor_admin_pin_' + user.uid,
        value: pin,
      );
      _adminPin.clear();
      _adminPinConfirm.clear();
      if (mounted) setState(() => _hasAdminPin = true);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ رمز تأكيد الإدارة على هذا الجهاز.')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر حفظ رمز الإدارة.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _savePin() async {
    final pin = _pin.text.trim();
    if (!RegExp(r'^[0-9]{4}$').hasMatch(pin)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل رمزًا مكونًا من 4 أرقام بالضبط.')),
      );
      return;
    }
    if (pin != _pinConfirm.text.trim()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الرمزان غير متطابقين.')),
      );
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    setState(() => _saving = true);
    try {
      await _secureStorage.write(
        key: 'hospital_visitor_pin_' + user.uid,
        value: pin,
      );
      await _secureStorage.delete(
        key: 'hospital_visitor_pin_failed_attempts_' + user.uid,
      );
      await _secureStorage.delete(
        key: 'hospital_visitor_pin_locked_until_' + user.uid,
      );
      if (mounted) setState(() => _hasPin = true);
      _pin.clear();
      _pinConfirm.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ رمز الدخول على هذا الجهاز فقط.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر حفظ الرمز الآمن على الجهاز.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removePin() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      await _secureStorage.delete(
        key: 'hospital_visitor_pin_' + user.uid,
      );
      await _secureStorage.delete(
        key: 'hospital_visitor_pin_failed_attempts_' + user.uid,
      );
      await _secureStorage.delete(
        key: 'hospital_visitor_pin_locked_until_' + user.uid,
      );
      if (mounted) setState(() => _hasPin = false);
      _pin.clear();
      _pinConfirm.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إلغاء رمز الدخول السريع.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر إلغاء الرمز.')),
        );
      }
    }
  }

  Future<void> _confirmLockApp() async {
    final shouldLock = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('قفل التطبيق'),
        content: const Text(
          'سيُقفل التطبيق مع إبقاء جلسة الحساب محفوظة بأمان على هذا الجهاز. '
          'يمكنك العودة بالرمز السريع أو بالبريد الإلكتروني وكلمة المرور. '
          'لن يتم إنهاء جلسة الحساب.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('قفل التطبيق'),
          ),
        ],
      ),
    );
    if (shouldLock != true || !mounted) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    await _secureStorage.write(
      key: 'hospital_visitor_local_lock_${user.uid}',
      value: 'locked',
    );
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AuthScreen()),
      (_) => false,
    );
  }


  Future<void> _confirmSignOut() async {
    final shouldSignOut = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تسجيل الخروج من الحساب؟'),
        content: const Text(
          'ستنتهي جلسة الحساب على هذا الجهاز وتعود إلى شاشة تسجيل الدخول. '
          'لن تُحذف بياناتك أو رمز الدخول السريع المحفوظ على هذا الهاتف.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB42318)),
            child: const Text('تسجيل الخروج'),
          ),
        ],
      ),
    );
    if (shouldSignOut != true || !mounted) return;

    setState(() => _saving = true);
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await _secureStorage.delete(
          key: 'hospital_visitor_local_lock_${user.uid}',
        );
      }
      await FirebaseAuth.instance.signOut();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AuthScreen()),
        (_) => false,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر تسجيل الخروج. تحقق من الاتصال وحاول مجددًا.')),
        );
        setState(() => _saving = false);
      }
    }
  }

  String _roleLabel(String role) {
    switch (role) {
      case 'admin': return 'الإدارة';
      case 'supervisor': return 'مشرف';
      case 'security_officer': return 'ضابط أمن';
      default: return 'غير محدد';
    }
  }

  Widget _sectionHeading(IconData icon, String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFFEAF2F9),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: _navy, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(
                  color: _navy, fontSize: 16, fontWeight: FontWeight.w900,
                )),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(
                  color: Color(0xFF647487), fontSize: 11, height: 1.4,
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE1E9F0)),
        boxShadow: const [
          BoxShadow(color: Color(0x0A082B55), blurRadius: 16, offset: Offset(0, 5)),
        ],
      ),
      child: child,
    );
  }

  Widget _smallAction({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    bool destructive = false,
  }) {
    final color = destructive ? const Color(0xFFAD4545) : _navy;
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: destructive ? const Color(0xFFE8CACA) : const Color(0xFFD5E0E9)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _settingIcon(IconData icon, Color color) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(icon, color: color, size: 22),
    );
  }

  Widget _sectionLabel(String title) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 22, bottom: 8, start: 4),
      child: Text(
        title,
        style: const TextStyle(
          color: _navy,
          fontSize: 17,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _settingTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    return Theme(
      data: Theme.of(context).copyWith(
        dividerColor: Colors.transparent,
        splashColor: const Color(0x10082B55),
        highlightColor: const Color(0x08082B55),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
        leading: _settingIcon(icon, color),
        title: Text(title, style: const TextStyle(
          color: _navy, fontSize: 14, fontWeight: FontWeight.w800,
        )),
        subtitle: Text(subtitle, style: const TextStyle(
          color: Color(0xFF718096), fontSize: 11, height: 1.5,
        )),
        trailing: const Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: Color(0xFF718096)),
        children: children,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photoUrl.text.trim();
    final photoProvider = _photoProvider(photo);
    final isStaff = _role == 'security_officer' || _role == 'supervisor';
    final isAdmin = _role == 'admin';
    final roleTitle = _roleLabel(_role);
    final displayName = _name.text.trim().isEmpty ? 'ملف الموظف' : _name.text.trim();
    final pageBackground = const Color(0xFFF7F9FC);

    return Scaffold(
      backgroundColor: pageBackground,
      appBar: AppBar(
        title: const Text('حسابي'),
        centerTitle: true,
        backgroundColor: pageBackground,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
                children: [
                  // رأس بسيط بلا بطاقة ملونة أو إطار زخرفي للصورة.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      GestureDetector(
                        onTap: _saving ? null : _pickPhoto,
                        child: Stack(
                          alignment: Alignment.bottomRight,
                          children: [
                            CircleAvatar(
                              radius: 34,
                              backgroundColor: const Color(0xFFE8EEF5),
                              backgroundImage: photoProvider,
                              child: photoProvider == null
                                  ? const Icon(Icons.person_rounded, size: 38, color: _navy)
                                  : null,
                            ),
                            Container(
                              padding: const EdgeInsets.all(5),
                              decoration: const BoxDecoration(
                                color: _navy,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.edit_rounded, size: 13, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(displayName, maxLines: 2, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: _navy, fontSize: 19, fontWeight: FontWeight.w900)),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                const Icon(Icons.verified_user_outlined, size: 15, color: Color(0xFF3975A8)),
                                const SizedBox(width: 5),
                                Text(roleTitle, style: const TextStyle(color: Color(0xFF63758A), fontSize: 12, fontWeight: FontWeight.w700)),
                                if (isStaff) ...[
                                  const SizedBox(width: 10),
                                  const Icon(Icons.schedule_rounded, size: 14, color: Color(0xFF8797A8)),
                                  const SizedBox(width: 4),
                                  Text('الشفت $_currentShift', style: const TextStyle(color: Color(0xFF63758A), fontSize: 11)),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _saving ? null : () => setState(() => _editingProfile = !_editingProfile),
                        icon: Icon(_editingProfile ? Icons.close_rounded : Icons.edit_outlined, size: 17),
                        label: Text(_editingProfile ? 'إغلاق' : 'تعديل'),
                        style: TextButton.styleFrom(foregroundColor: _navy),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  _sectionLabel('معلومات الحساب'),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                    decoration: const BoxDecoration(
                      border: Border(
                        top: BorderSide(color: Color(0xFFDDE5ED)),
                        bottom: BorderSide(color: Color(0xFFDDE5ED)),
                      ),
                    ),
                    child: Column(
                      children: [
                        _infoRow(Icons.person_outline_rounded, 'الاسم', displayName),
                        _infoRow(Icons.phone_outlined, 'رقم الهاتف', _phone.text.trim().isEmpty ? 'غير مسجل' : _phone.text.trim()),
                        _infoRow(Icons.email_outlined, 'البريد الإلكتروني', _email.isEmpty ? 'غير مسجل' : _email),
                      ],
                    ),
                  ),
                  if (_editingProfile) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFE3EAF1)),
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text('تعديل البيانات الشخصية', style: TextStyle(color: _navy, fontWeight: FontWeight.w900, fontSize: 15)),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _name,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(labelText: 'الاسم الكامل', prefixIcon: Icon(Icons.person_outline_rounded)),
                              validator: (value) {
                                final name = (value ?? '').trim();
                                if (isStaff) {
                                  final parts = name.split(RegExp(r'\s+')).where((part) => part.isNotEmpty).length;
                                  return parts < 4 ? 'أدخل الاسم الرباعي كاملاً' : null;
                                }
                                return name.length < 3 ? 'أدخل الاسم الكامل' : null;
                              },
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _phone,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(labelText: 'رقم الهاتف', prefixIcon: Icon(Icons.phone_outlined)),
                              validator: (value) {
                                final digits = (value ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                                return digits.length < 9 ? 'أدخل رقم هاتف صحيحاً' : null;
                              },
                            ),
                            if (isStaff) ...[
                              const SizedBox(height: 12),
                              DropdownButtonFormField<String>(
                                value: _currentShift,
                                decoration: const InputDecoration(labelText: 'الشفت الحالي', prefixIcon: Icon(Icons.schedule_rounded)),
                                items: const [
                                  DropdownMenuItem(value: 'A', child: Text('الشفت A')),
                                  DropdownMenuItem(value: 'B', child: Text('الشفت B')),
                                  DropdownMenuItem(value: 'C', child: Text('الشفت C')),
                                ],
                                onChanged: _saving ? null : (value) {
                                  if (value != null) setState(() => _currentShift = value);
                                },
                              ),
                            ],
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              onPressed: _saving ? null : _save,
                              icon: _saving
                                  ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                  : const Icon(Icons.save_outlined),
                              label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ البيانات'),
                            ),
                            const SizedBox(height: 6),
                            OutlinedButton.icon(
                              onPressed: _saving ? null : _pickPhoto,
                              icon: const Icon(Icons.photo_camera_outlined),
                              label: const Text('تغيير الصورة الشخصية'),
                            ),
                            if (photo.isNotEmpty) ...[
                              TextButton.icon(
                                onPressed: _saving ? null : _removePhoto,
                                icon: const Icon(Icons.delete_outline_rounded),
                                label: const Text('إزالة الصورة'),
                                style: TextButton.styleFrom(foregroundColor: const Color(0xFFB42318)),
                              ),
                              if (photo != _savedPhoto)
                                TextButton.icon(
                                  onPressed: _saving ? null : _savePhoto,
                                  icon: const Icon(Icons.cloud_upload_outlined),
                                  label: const Text('حفظ الصورة'),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                  _sectionLabel('إعدادات الحساب'),
                  if (isAdmin)
                    _settingTile(
                      icon: Icons.admin_panel_settings_outlined,
                      color: const Color(0xFF235B91),
                      title: 'إعدادات الإدارة',
                      subtitle: 'تحديث كلمة المرور وبيانات الدخول',
                      children: [
                        TextField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(labelText: 'البريد الإلكتروني', prefixIcon: Icon(Icons.email_outlined)),
                        ),
                        if (_emailController.text.trim() != _email) ...[
                          const SizedBox(height: 8),
                          FilledButton.tonalIcon(
                            onPressed: _saving ? null : _saveEmail,
                            icon: const Icon(Icons.mark_email_read_outlined),
                            label: const Text('تحديث البريد الإلكتروني'),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextField(
                          controller: _currentPassword,
                          obscureText: true,
                          decoration: const InputDecoration(labelText: 'كلمة المرور الحالية', prefixIcon: Icon(Icons.lock_outline_rounded)),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _newPassword,
                          obscureText: true,
                          decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة', prefixIcon: Icon(Icons.password_rounded)),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.tonalIcon(
                          onPressed: _saving ? null : _savePassword,
                          icon: const Icon(Icons.save_outlined),
                          label: const Text('حفظ كلمة المرور'),
                        ),
                      ],
                    ),
                  if (isAdmin)
                    _settingTile(
                      icon: Icons.verified_user_outlined,
                      color: const Color(0xFF1D9B72),
                      title: 'رمز تأكيد الإدارة',
                      subtitle: _hasAdminPin ? 'يوجد رمز محفوظ على هذا الجهاز' : 'لم يتم إعداد رمز الإدارة بعد',
                      children: [
                        TextField(
                          controller: _adminPin,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
                          decoration: const InputDecoration(labelText: 'رمز الإدارة الجديد (5 أرقام)', prefixIcon: Icon(Icons.pin_outlined)),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _adminPinConfirm,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
                          decoration: const InputDecoration(labelText: 'تأكيد رمز الإدارة', prefixIcon: Icon(Icons.verified_user_outlined)),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.tonalIcon(
                          onPressed: _saving ? null : _saveAdminPin,
                          icon: const Icon(Icons.save_outlined),
                          label: const Text('حفظ رمز الإدارة'),
                        ),
                      ],
                    ),
                  _settingTile(
                    icon: Icons.fingerprint_rounded,
                    color: const Color(0xFF7952C7),
                    title: 'الأمان والدخول السريع',
                    subtitle: _hasPin ? 'رمز PIN مفعّل على هذا الجهاز' : 'إعداد رمز دخول سريع وقفل التطبيق',
                    children: [
                      Text(
                        _hasPin ? 'رمز الدخول السريع مفعّل على هذا الجهاز.' : 'لم يتم إعداد رمز دخول سريع لهذا الجهاز.',
                        style: const TextStyle(color: Color(0xFF647487), fontSize: 12),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _pin,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                        decoration: const InputDecoration(labelText: 'رمز PIN الجديد (4 أرقام)', prefixIcon: Icon(Icons.pin_outlined)),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _pinConfirm,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                        decoration: const InputDecoration(labelText: 'تأكيد رمز PIN', prefixIcon: Icon(Icons.lock_outline_rounded)),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        onPressed: _saving ? null : _savePin,
                        icon: const Icon(Icons.lock_reset_rounded),
                        label: Text(_hasPin ? 'تحديث رمز PIN' : 'تفعيل رمز PIN'),
                      ),
                      if (_hasPin)
                        TextButton.icon(
                          onPressed: _saving ? null : _removePin,
                          icon: const Icon(Icons.delete_outline_rounded),
                          label: const Text('إلغاء رمز الدخول السريع'),
                          style: TextButton.styleFrom(foregroundColor: const Color(0xFFB42318)),
                        ),
                      const SizedBox(height: 8),
                      const Text(
                        'يُحفظ الرمز على هذا الهاتف فقط، ولا يحل محل كلمة المرور بعد تسجيل الخروج الكامل.',
                        style: TextStyle(color: Color(0xFF718096), fontSize: 11, height: 1.5),
                      ),
                    ],
                  ),
                  _settingTile(
                    icon: Icons.photo_outlined,
                    color: const Color(0xFF1497A5),
                    title: 'الصورة الشخصية',
                    subtitle: photo.isEmpty ? 'لم تتم إضافة صورة' : 'تغيير الصورة أو إزالتها',
                    children: [
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _pickPhoto,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('اختيار صورة'),
                      ),
                      if (photo.isNotEmpty) ...[
                        TextButton.icon(
                          onPressed: _saving ? null : _removePhoto,
                          icon: const Icon(Icons.delete_outline_rounded),
                          label: const Text('إزالة الصورة'),
                        ),
                        if (photo != _savedPhoto)
                          FilledButton.tonalIcon(
                            onPressed: _saving ? null : _savePhoto,
                            icon: const Icon(Icons.cloud_upload_outlined),
                            label: const Text('حفظ الصورة'),
                          ),
                      ],
                    ],
                  ),
                  _settingTile(
                    icon: Icons.lock_outline_rounded,
                    color: const Color(0xFFE58B2A),
                    title: 'قفل التطبيق',
                    subtitle: 'قفل الجلسة مؤقتاً مع الاحتفاظ بتسجيل الدخول',
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _saving ? null : _confirmLockApp,
                        icon: const Icon(Icons.lock_outline_rounded),
                        label: const Text('قفل التطبيق الآن'),
                      ),
                    ],
                  ),
                  _settingTile(
                    icon: Icons.info_outline_rounded,
                    color: const Color(0xFF2878C8),
                    title: 'حول التطبيق',
                    subtitle: 'معلومات النظام والمؤسس',
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FounderScreen())),
                        icon: const Icon(Icons.info_outline_rounded),
                        label: const Text('عن التطبيق والمؤسس'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  TextButton.icon(
                    onPressed: _saving ? null : _confirmSignOut,
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('تسجيل الخروج من الحساب'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFB42318),
                      textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Center(
                    child: Text(
                      'نظام زوار مستشفى الزرقاء الحكومي',
                      style: TextStyle(color: Color(0xFF98A4B1), fontSize: 10, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      child: Row(
        children: [
          Icon(icon, size: 19, color: const Color(0xFF6C8094)),
          const SizedBox(width: 12),
          SizedBox(
            width: 104,
            child: Text(label, style: const TextStyle(color: Color(0xFF718096), fontSize: 12)),
          ),
          Expanded(
            child: Text(value, textAlign: TextAlign.end, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: _navy, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}
