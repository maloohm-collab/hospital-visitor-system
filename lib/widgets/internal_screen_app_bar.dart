import 'package:flutter/material.dart';

/// Shared light, centered header for internal screens.
/// Keeps each screen's title/actions/tabs while applying the approved visual style.
class InternalScreenAppBar extends StatelessWidget implements PreferredSizeWidget {
  const InternalScreenAppBar({
    super.key,
    required this.title,
    this.actions,
    this.bottom,
  });

  final String title;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;

  static const _navy = Color(0xFF183B5B);
  static const _muted = Color(0xFF78899A);

  @override
  Size get preferredSize => Size.fromHeight(78 + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    return AppBar(
      centerTitle: true,
      toolbarHeight: 78,
      backgroundColor: const Color(0xFFF7F9FC),
      foregroundColor: _navy,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      actions: actions,
      bottom: bottom,
      title: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _navy,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            'موظفو شركة الصخرة للخدمات والاستشارات الأمنية',
            textAlign: TextAlign.center,
            style: TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w500),
          ),
          const Text(
            'مستشفى الزرقاء الحكومي الجديد',
            textAlign: TextAlign.center,
            style: TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}
