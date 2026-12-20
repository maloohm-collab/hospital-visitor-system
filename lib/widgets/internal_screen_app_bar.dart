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

  @override
  Size get preferredSize => Size.fromHeight(79 + (bottom?.preferredSize.height ?? 0));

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
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(1 + (bottom?.preferredSize.height ?? 0)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(height: 1, color: Colors.black),
            if (bottom != null) bottom!,
          ],
        ),
      ),
      title: Text(
        title,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: _navy,
          fontSize: 19,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
