import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

/// A compact, shared reaction bar. Each participant has one reaction per item.
class MessageReactions extends StatelessWidget {
  const MessageReactions({
    super.key,
    required this.contentRef,
    required this.ownerUid,
    required this.contentLabel,
    this.canReact = true,
  });

  final DocumentReference<Map<String, dynamic>> contentRef;
  final String ownerUid;
  final String contentLabel;
  final bool canReact;

  static Future<void> notifyViewed({
    required DocumentReference<Map<String, dynamic>> contentRef,
    required String ownerUid,
    required String contentLabel,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || ownerUid.isEmpty || ownerUid == user.uid) return;
    final db = FirebaseFirestore.instance;
    final ownerProfiles = await db.collection('users')
        .where(FieldPath.documentId, isEqualTo: ownerUid)
        .where('status', isEqualTo: 'active')
        .limit(1)
        .get();
    if (ownerProfiles.docs.isEmpty) return;
    final notification = db.collection('notifications').doc();
    await notification.set({
      'notificationId': notification.id,
      'recipientUid': ownerUid,
      'recipientRole': (ownerProfiles.docs.first.data()['role'] ?? '').toString(),
      'senderUid': user.uid,
      'senderEmail': user.email ?? '',
      'senderName': (user.displayName?.trim().isNotEmpty == true)
          ? user.displayName!.trim()
          : (user.email ?? 'مستخدم'),
      'title': 'تمت مشاهدة $contentLabel',
      'body': '${(user.displayName?.trim().isNotEmpty == true) ? user.displayName!.trim() : 'أحد المستخدمين'} اطّلع على $contentLabel',
      'priority': 'normal',
      'read': false,
      'kind': 'content_viewed',
      'relatedId': contentRef.id,
      'relatedType': contentRef.parent.id,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  static const Map<String, String> reactions = {
    '👍': 'إعجاب',
    '❤️': 'قلب',
    '😡': 'غاضب',
    '😂': 'ضحك',
    '🙏': 'شكراً',
  };

  Future<void> _toggle(BuildContext context, String emoji) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final uid = user.uid;
    final ref = contentRef.collection('reactions').doc(uid);
    final db = FirebaseFirestore.instance;
    try {
      await db.runTransaction((transaction) async {
        final existing = await transaction.get(ref);
        if (existing.exists && existing.data()?['emoji'] == emoji) {
          transaction.delete(ref);
          return;
        }
        transaction.set(ref, {
          'uid': uid,
          'name': (user.displayName?.trim().isNotEmpty == true)
              ? user.displayName!.trim()
              : (user.email ?? 'مستخدم'),
          'emoji': emoji,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      });
      final latest = await ref.get();
      if (latest.exists && ownerUid.isNotEmpty && ownerUid != uid) {
        try {
          final ownerProfiles = await db.collection('users')
              .where(FieldPath.documentId, isEqualTo: ownerUid)
              .where('status', isEqualTo: 'active')
              .limit(1)
              .get();
          if (ownerProfiles.docs.isNotEmpty) {
            final ownerRole = (ownerProfiles.docs.first.data()['role'] ?? '').toString();
            final notification = db.collection('notifications').doc();
            await notification.set({
              'notificationId': notification.id,
              'recipientUid': ownerUid,
              'recipientRole': ownerRole,
              'senderUid': uid,
              'senderEmail': user.email ?? '',
              'senderName': latest.data()?['name'] ?? 'مستخدم',
              'title': 'تفاعل جديد على $contentLabel',
              'body': '${latest.data()?['name'] ?? 'مستخدم'} تفاعل بـ $emoji على $contentLabel',
              'priority': 'normal',
              'read': false,
              'kind': 'content_reaction',
              'relatedId': contentRef.id,
              'relatedType': contentRef.parent.id,
              'reaction': emoji,
              'createdAt': FieldValue.serverTimestamp(),
            });
          }
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('تم حفظ التفاعل، لكن تعذر إرسال إشعار لصاحب المحتوى.')),
            );
          }
        }
      }
    } on FirebaseException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تسجيل التفاعل (${error.code}).')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر تسجيل التفاعل حالياً.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: contentRef.collection('reactions').snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? [];
        final counts = <String, int>{};
        String? mine;
        for (final doc in docs) {
          final data = doc.data();
          final emoji = data['emoji']?.toString() ?? '';
          if (reactions.containsKey(emoji)) {
            counts[emoji] = (counts[emoji] ?? 0) + 1;
            if (doc.id == uid) mine = emoji;
          }
        }
        return Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final entry in reactions.entries)
              if (canReact)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: Text(entry.key, style: const TextStyle(fontSize: 16)),
                  label: Text('${counts[entry.key] ?? 0}'),
                  backgroundColor: mine == entry.key
                      ? const Color(0xFFDCEBE7)
                      : null,
                  side: BorderSide(
                    color: mine == entry.key
                        ? const Color(0xFF16845B)
                        : const Color(0xFFDCE5ED),
                  ),
                  onPressed: () => _toggle(context, entry.key),
                )
              else if ((counts[entry.key] ?? 0) > 0)
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Text(entry.key),
                  label: Text('${counts[entry.key]}'),
                ),
            if (snapshot.hasError)
              const Text('تعذر تحميل التفاعلات', style: TextStyle(fontSize: 11)),
          ],
        );
      },
    );
  }
}
