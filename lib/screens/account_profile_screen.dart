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
import '../widgets/official_hospital_header.dart';
import 'founder_screen.dart';

/// ملف الحساب: يسمح بتعديل البيانات الشخصية فقط، ولا يتيح تغيير الدور أو حالة الحساب.
class AccountProfileScreen extends StatefulWidget {
  const AccountProfileScreen({super.key});

  @override
  State<AccountProfileScreen> createState() => _AccountProfileScreenState();
}

class _AccountProfileScreenState extends State<AccountProfileScreen> {
  static const _navy = Color(0xFF082B55);
  static const _teal = Color(0xFF12B8B0);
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
    if (user == null ||
        (name == _savedName &&
            (!isStaff || (phone == _savedPhone && _currentShift == _savedShift)))) {
      return;
    }
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
        'displayName': name,
        if (isStaff) 'phone': phone,
        if (isStaff) 'currentShift': _currentShift,
        if (isStaff) 'profileCompleted': true,
      });
      await user.updateDisplayName(name);
      _savedName = name;
      if (isStaff) _savedPhone = phone;
      _savedShift = _currentShift;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ بيانات الحساب بنجاح.')),
      );
    } on FirebaseException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر حفظ الاسم (${error.code}).')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر حفظ الاسم. حاول مجددًا.')),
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

  Future<void> _savePhone() async {
    if (!await _confirmAdminPin()) return;
    final value = _phone.text.trim();
    if (value.isNotEmpty && value.replaceAll(RegExp(r'[^0-9+]'), '').length < 9) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل رقم هاتف صحيحًا أو اترك الحقل فارغًا.')),
      );
      return;
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).update({'phone': value});
      _savedPhone = value;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ رقم الهاتف دون توثيق.')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر حفظ رقم الهاتف.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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

  @override
  Widget build(BuildContext context) {
    final photo = _photoUrl.text.trim();
    final photoProvider = _photoProvider(photo);
    final isStaff = _role == 'security_officer' || _role == 'supervisor';
    final isAdmin = _role == 'admin';
    final roleTitle = _roleLabel(_role);
    final displayName = _name.text.trim().isEmpty ? 'ملف الموظف' : _name.text.trim();

    return Scaffold(
      appBar: AppBar(
        title: const Text('حسابي'),
        centerTitle: true,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                children: [
                  // بطاقة تعريف موحدة لجميع الأدوار.
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                        colors: [_navy, Color(0xFF174F7B), Color(0xFF23658A)],
                      ),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: const [
                        BoxShadow(color: Color(0x1C082B55), blurRadius: 18, offset: Offset(0, 8)),
                      ],
                    ),
                    child: Column(
                      children: [
                        Stack(
                          alignment: Alignment.bottomRight,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white.withValues(alpha: 0.72), width: 2),
                              ),
                              child: CircleAvatar(
                                radius: 43,
                                backgroundColor: const Color(0xFFEAF2F8),
                                backgroundImage: photoProvider,
                                child: photoProvider == null
                                    ? const Icon(Icons.person_rounded, size: 48, color: _navy)
                                    : null,
                              ),
                            ),
                            Material(
                              color: const Color(0xFFD9AC55),
                              shape: const CircleBorder(),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: _saving ? null : _pickPhoto,
                                child: const Padding(
                                  padding: EdgeInsets.all(8),
                                  child: Icon(Icons.camera_alt_rounded, size: 17, color: _navy),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 13),
                        Text(
                          displayName,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 9),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.verified_user_rounded, color: Color(0xFFE8C879), size: 15),
                              const SizedBox(width: 6),
                              Text(roleTitle, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                            ],
                          ),
                        ),
                        if (isStaff) ...[
                          const SizedBox(height: 13),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.schedule_rounded, size: 16, color: Color(0xFFE8C879)),
                                const SizedBox(width: 7),
                                Text('الشفت الحالي  •  $_currentShift', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _smallAction(
                              icon: Icons.photo_library_outlined,
                              label: 'تغيير الصورة',
                              onPressed: _saving ? null : _pickPhoto,
                            ),
                            if (photo.isNotEmpty)
                              _smallAction(
                                icon: Icons.delete_outline_rounded,
                                label: 'حذف الصورة',
                                destructive: true,
                                onPressed: _saving ? null : _removePhoto,
                              ),
                            if (photo != _savedPhoto)
                              _smallAction(
                                icon: Icons.cloud_upload_outlined,
                                label: 'حفظ الصورة',
                                onPressed: _saving ? null : _savePhoto,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // البيانات الشخصية ووسائل التواصل.
                  _sectionCard(
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _sectionHeading(Icons.badge_outlined, 'البيانات الشخصية', 'معلومات الحساب ووسائل التواصل'),
                          TextFormField(
                            controller: _name,
                            onChanged: (_) { if (mounted) setState(() {}); },
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'الاسم الكامل',
                              prefixIcon: Icon(Icons.person_outline_rounded),
                            ),
                            validator: (value) {
                              final parts = (value ?? '').trim().split(RegExp(r'\s+'))
                                  .where((part) => part.isNotEmpty).length;
                              final requiresFour = _role == 'security_officer' || _role == 'supervisor';
                              return parts < (requiresFour ? 4 : 3)
                                  ? (requiresFour ? 'أدخل الاسم الرباعي كاملاً' : 'أدخل الاسم الكامل')
                                  : null;
                            },
                          ),
                          const SizedBox(height: 13),
                          TextFormField(
                            controller: _phone,
                            onChanged: (_) { if (mounted) setState(() {}); },
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'رقم الهاتف',
                              hintText: '07XXXXXXXX',
                              prefixIcon: Icon(Icons.phone_outlined),
                            ),
                            validator: (value) {
                              if (!isStaff) return null;
                              final digits = (value ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                              return digits.length < 9 ? 'أدخل رقم هاتف صحيحاً' : null;
                            },
                          ),
                          if (isStaff) ...[
                            const SizedBox(height: 13),
                            DropdownButtonFormField<String>(
                              value: _currentShift,
                              decoration: const InputDecoration(
                                labelText: 'الشفت الحالي',
                                prefixIcon: Icon(Icons.schedule_rounded),
                              ),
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
                          const SizedBox(height: 13),
                          if (isAdmin)
                            TextFormField(
                              controller: _emailController,
                              onChanged: (_) { if (mounted) setState(() {}); },
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'البريد الإلكتروني',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                            )
                          else
                            TextFormField(
                              initialValue: _email,
                              readOnly: true,
                              decoration: const InputDecoration(
                                labelText: 'البريد الإلكتروني',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                            ),
                          if (isAdmin && _emailController.text.trim() != _email) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton.icon(
                                onPressed: _saving ? null : _saveEmail,
                                icon: const Icon(Icons.save_outlined),
                                label: const Text('حفظ البريد الإلكتروني'),
                              ),
                            ),
                          ],
                          if (!isStaff && _phone.text.trim() != _savedPhone) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton.icon(
                                onPressed: _saving ? null : _savePhone,
                                icon: const Icon(Icons.save_outlined),
                                label: const Text('حفظ رقم الهاتف'),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          if (_name.text.trim() != _savedName || (isStaff && (_phone.text.trim() != _savedPhone || _currentShift != _savedShift)))
                            FilledButton.icon(
                              onPressed: _saving ? null : _save,
                              icon: _saving
                                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                  : const Icon(Icons.check_circle_outline_rounded),
                              label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ التغييرات'),
                            ),
                          const SizedBox(height: 4),
                          const Text(
                            'لا يمكن تعديل الدور أو حالة الحساب من هذه الشاشة؛ هذه الصلاحيات للإدارة فقط.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11, height: 1.5, color: Color(0xFF647487)),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // إعدادات الإدارة محصورة بمدير الموقع.
                  if (isAdmin) ...[
                    _sectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _sectionHeading(Icons.admin_panel_settings_outlined, 'إعدادات الإدارة', 'تحديث بيانات الدخول ورمز تأكيد الإدارة'),
                          TextField(
                            controller: _currentPassword,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'كلمة المرور الحالية',
                              prefixIcon: Icon(Icons.lock_outline_rounded),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _newPassword,
                            onChanged: (_) { if (mounted) setState(() {}); },
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'كلمة المرور الجديدة',
                              prefixIcon: Icon(Icons.password_rounded),
                            ),
                          ),
                          if (_newPassword.text.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton.icon(
                                onPressed: _saving ? null : _savePassword,
                                icon: const Icon(Icons.save_outlined),
                                label: const Text('حفظ كلمة المرور'),
                              ),
                            ),
                          ],
                          const Divider(height: 28),
                          Text(
                            'رمز تأكيد الإدارة • 5 أرقام',
                            style: const TextStyle(color: _navy, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _hasAdminPin
                                ? 'يوجد رمز إدارة محفوظ على هذا الجهاز. أدخل رمزاً جديداً لتغييره.'
                                : 'يمكنك تعيين رمز الإدارة الآن أو لاحقاً.',
                            style: const TextStyle(color: Color(0xFF647487), fontSize: 12, height: 1.5),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _adminPin,
                            onChanged: (_) { if (mounted) setState(() {}); },
                            obscureText: true,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
                            decoration: const InputDecoration(
                              labelText: 'رمز الإدارة الجديد',
                              prefixIcon: Icon(Icons.pin_outlined),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _adminPinConfirm,
                            onChanged: (_) { if (mounted) setState(() {}); },
                            obscureText: true,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
                            decoration: const InputDecoration(
                              labelText: 'تأكيد رمز الإدارة',
                              prefixIcon: Icon(Icons.verified_user_outlined),
                            ),
                          ),
                          if (_adminPin.text.isNotEmpty || _adminPinConfirm.text.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: _saving ? null : _saveAdminPin,
                              icon: const Icon(Icons.save_outlined),
                              label: const Text('حفظ رمز الإدارة'),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // PIN موحد للحسابات الثلاثة.
                  _sectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _sectionHeading(Icons.shield_outlined, 'الأمان والدخول السريع', 'إدارة رمز PIN الخاص بهذا الجهاز'),
                        Container(
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: _hasPin ? const Color(0xFFEAF7F3) : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _hasPin ? Icons.verified_user_rounded : Icons.info_outline_rounded,
                                color: _hasPin ? const Color(0xFF25846D) : const Color(0xFF647487),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  _hasPin ? 'رمز الدخول السريع مفعّل على هذا الجهاز' : 'لم يتم إعداد رمز دخول سريع لهذا الجهاز',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _navy),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 13),
                        TextField(
                          controller: _pin,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                          decoration: const InputDecoration(
                            labelText: 'رمز PIN الجديد (4 أرقام)',
                            prefixIcon: Icon(Icons.pin_outlined),
                            counterText: '',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _pinConfirm,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                          decoration: const InputDecoration(
                            labelText: 'تأكيد رمز PIN',
                            prefixIcon: Icon(Icons.lock_outline_rounded),
                          ),
                        ),
                        const SizedBox(height: 13),
                        FilledButton.icon(
                          onPressed: _saving ? null : _savePin,
                          icon: const Icon(Icons.lock_reset_rounded),
                          label: Text(_hasPin ? 'تحديث رمز PIN' : 'تفعيل رمز PIN'),
                        ),
                        if (_hasPin) ...[
                          const SizedBox(height: 8),
                          _smallAction(
                            icon: Icons.delete_outline_rounded,
                            label: 'إلغاء رمز الدخول السريع',
                            destructive: true,
                            onPressed: _saving ? null : _removePin,
                          ),
                        ],
                        const SizedBox(height: 10),
                        const Text(
                          'يُحفظ الرمز بأمان على هذا الهاتف فقط، ولا يحل محل كلمة المرور بعد تسجيل الخروج الكامل.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Color(0xFF647487), fontSize: 11, height: 1.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  _sectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _sectionHeading(Icons.more_horiz_rounded, 'معلومات وإجراءات الحساب', 'خيارات إضافية لإدارة جلسة التطبيق'),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.push(context, MaterialPageRoute(
                            builder: (_) => const FounderScreen(),
                          )),
                          icon: const Icon(Icons.info_outline_rounded),
                          label: const Text('عن التطبيق والمؤسس'),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _saving ? null : _confirmLockApp,
                          icon: const Icon(Icons.lock_outline_rounded),
                          label: const Text('قفل التطبيق'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _navy,
                            side: const BorderSide(color: Color(0xFFD5E0E9)),
                            minimumSize: const Size.fromHeight(48),
                          ),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _saving ? null : _confirmSignOut,
                          icon: const Icon(Icons.logout_rounded),
                          label: const Text('تسجيل الخروج من الحساب'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFAD4545),
                            side: const BorderSide(color: Color(0xFFE8CACA)),
                            minimumSize: const Size.fromHeight(48),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Center(
                    child: Text(
                      'نظام زوار مستشفى الزرقاء الحكومي',
                      style: TextStyle(color: Color(0xFF8795A3), fontSize: 10, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
