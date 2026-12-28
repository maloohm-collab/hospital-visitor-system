import '../widgets/internal_screen_app_bar.dart';
import 'dart:io';

import 'package:arabic_reshaper/arabic_reshaper.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../widgets/message_reactions.dart';

const String _roleLabelKey = '__roleLabel';
const String _roleNameKey = '__roleName';

String _roleDescriptorFromValues(Map<String, dynamic> values) {
  final label = (values[_roleLabelKey] ?? '').toString().trim();
  final name = (values[_roleNameKey] ?? '').toString().trim();
  if (label.isEmpty || name.isEmpty) return '';
  return '$label: $name';
}

String _normalizedTemplateFieldLabel(String label) => label
    .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll(RegExp(r'\s+'), '')
    .trim();

bool _isAutomaticTemplateDateField(String label) {
  final value = _normalizedTemplateFieldLabel(label);
  return value == 'اليوم' || value == 'التاريخ' || value == 'الوقت' ||
      value.contains('تاريخالتقرير') || value.contains('وقتالقرير');
}

int _templateMainFieldOrder(String label) {
  final value = _normalizedTemplateFieldLabel(label);
  if (value.contains('الاسم') || value.startsWith('اسم') ||
      value.contains('اسمالمصاب') || value.contains('اسمالشخص') ||
      value.contains('اسمالمريض')) return 0;
  if (value.contains('منطقةالسكن') || value.contains('مكانالسكن') ||
      value == 'السكن' || value == 'المنطقة') return 1;
  if (value == 'العمر' || value.contains('عمر')) return 2;
  if (value.contains('عددالمرافقين') || value.contains('المرافقين')) return 3;
  return 4;
}

int _templatePreviewFieldGroup(Map<String, dynamic> field) {
  final label = (field['label'] ?? field['key'] ?? '').toString();
  if (_isAutomaticTemplateDateField(label)) return 3;
  return _templateMainFieldOrder(label) < 4 ? 1 : 2;
}

List<Map<String, dynamic>> _orderedPreviewTemplateFields(
    List<Map<String, dynamic>> fields) {
  final result = fields.where((field) => _templatePreviewFieldGroup(field) != 3).toList();
  result.sort((a, b) {
    final group = _templatePreviewFieldGroup(a).compareTo(_templatePreviewFieldGroup(b));
    return group != 0 ? group :
        _templateMainFieldOrder((a['label'] ?? '').toString())
            .compareTo(_templateMainFieldOrder((b['label'] ?? '').toString()));
  });
  return result;
}

class FieldNotesScreen extends StatefulWidget {
  const FieldNotesScreen({super.key, required this.userRole});
  final String userRole;
  @override
  State<FieldNotesScreen> createState() => _FieldNotesScreenState();
}

class _FieldNotesScreenState extends State<FieldNotesScreen> with SingleTickerProviderStateMixin {
  final db = FirebaseFirestore.instance;
  String get uid => FirebaseAuth.instance.currentUser?.uid ?? '';
  late final tabs = TabController(length: 2, vsync: this);
  bool get admin => widget.userRole == 'admin';
  bool get canWrite => admin || widget.userRole == 'supervisor';
  bool selectionMode = false;
  final Set<String> selectedNoteIds = <String>{};
  @override
  void dispose() { tabs.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF7F9FC),
    appBar: InternalScreenAppBar(
      title: selectionMode
          ? 'تم تحديد ${selectedNoteIds.length} ملاحظة'
          : 'الملاحظات الميدانية',
      actions: [
        if (canWrite)
          IconButton(
            tooltip: selectionMode ? 'إلغاء التحديد' : 'تحديد الملاحظات',
            icon: Icon(selectionMode ? Icons.close : Icons.checklist),
            onPressed: () => setState(() {
              selectionMode = !selectionMode;
              selectedNoteIds.clear();
            }),
          ),
        if (canWrite && selectionMode)
          IconButton(
            tooltip: 'إزالة المحدد من القائمة',
            icon: const Icon(Icons.delete_outline),
            onPressed: selectedNoteIds.isEmpty ? null : _removeSelectedNotes,
          ),
        if (admin)
          IconButton(
            icon: const Icon(Icons.library_books_outlined),
            tooltip: 'إدارة النماذج',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const FieldTemplateManager()),
            ),
          ),
      ],
      bottom: TabBar(
        controller: tabs,
        onTap: (_) => setState(() {
          selectionMode = false;
          selectedNoteIds.clear();
        }),
        labelColor: const Color(0xFF183B5B),
        unselectedLabelColor: const Color(0xFF78899A),
        indicatorColor: const Color(0xFF3975A8),
        tabs: const [Tab(text: 'الواردة'), Tab(text: 'المرسلة')],
      ),
    ),
    floatingActionButton: canWrite
        ? FloatingActionButton.extended(
            onPressed: compose,
            icon: const Icon(Icons.note_add_outlined),
            label: const Text('ملاحظة جديدة'),
          )
        : null,
    body: TabBarView(controller: tabs, children: [list(true), list(false)]),
  );

  Widget list(bool incoming) {
    final currentUid = uid;
    final q = !incoming
      ? db.collection('field_notes').where('senderUid', isEqualTo: currentUid)
      : widget.userRole == 'supervisor'
        ? db.collection('field_notes').where(Filter.or(
            Filter('recipientUids', arrayContains: currentUid),
            Filter('recipientMode', isEqualTo: 'all_supervisors'),
          ))
        : db.collection('field_notes').where('recipientUids', arrayContains: currentUid);

    return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
      stream: q.snapshots(),
      builder: (c,s) {
        if (s.hasError) {
          return Center(child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('تعذر تحميل ${incoming ? 'الواردة' : 'المرسلة'}: ${s.error}'),
          ));
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final docs = s.data!.docs.where((d) {
          final data = d.data();
          final hiddenFor = (data['hiddenFor'] as List? ?? const []);
          if (hiddenFor.contains(currentUid)) return false;
          return !(incoming && data['senderUid'] == currentUid
            && data['recipientMode'] == 'all_supervisors');
        }).toList()
          ..sort((a,b) {
            final av = a.data()['createdAt'], bv = b.data()['createdAt'];
            final ad = av is Timestamp ? av : Timestamp(0,0);
            final bd = bv is Timestamp ? bv : Timestamp(0,0);
            return bd.compareTo(ad);
          });
        if (docs.isEmpty) return Center(child: Text(
          incoming ? 'لا توجد ملاحظات واردة.' : 'لا توجد ملاحظات مرسلة.'));
        return ListView.builder(
          itemCount: docs.length,
          itemBuilder: (context,index) {
            final d=docs[index], v=d.data();
            final canSelect=canWrite && selectionMode;
            final selected=selectedNoteIds.contains(d.id);
            final recipients=(v['recipientNames'] as List? ?? const []).join('، ');
            final sender=(v['senderName'] ?? 'مستخدم').toString();
            final createdAt=v['createdAt'];
            final noteDate=createdAt is Timestamp
                ? createdAt.toDate().toLocal()
                : null;
            final dateLabel=noteDate==null
                ? 'التوقيت غير متوفر'
                : DateFormat('yyyy/MM/dd  •  HH:mm').format(noteDate);
            final otherParty=incoming ? 'من: $sender' : 'إلى: $recipients';
            return Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: Colors.white,
              elevation: selected ? 2 : 0.8,
              shadowColor: const Color(0xFF183B5B).withOpacity(0.08),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: selected
                      ? const Color(0xFF16877F)
                      : const Color(0xFFE1E7ED),
                  width: selected ? 1.5 : 1,
                ),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                leading: canSelect
                  ? Checkbox(
                      value:selected,
                      activeColor:const Color(0xFF16877F),
                      checkColor:Colors.white,
                      onChanged:(value)=>setState(() {
                        if(value==true){selectedNoteIds.add(d.id);}
                        else{selectedNoteIds.remove(d.id);}
                      }),
                    )
                  : const CircleAvatar(
                      backgroundColor: Color(0xFFEAF2F7),
                      child: Icon(Icons.assignment_outlined,color:Color(0xFF244A68)),
                    ),
                title: Text((v['title'] ?? 'ملاحظة ميدانية').toString(),
                  style: const TextStyle(
                    color: Color(0xFF183B5B),
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  )),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text((v['body'] ?? '').toString(),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF465565),
                          height: 1.5,
                          fontSize: 14,
                        )),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.person_outline, size: 16, color: Color(0xFF647789)),
                          const SizedBox(width: 5),
                          Expanded(child: Text(otherParty,
                            style: const TextStyle(
                              color: Color(0xFF526579),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ))),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F8),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.access_time, size: 15, color: Color(0xFF16877F)),
                            const SizedBox(width: 6),
                            Text(
                              '${incoming ? 'تاريخ الوصول' : 'تاريخ الإرسال'}: $dateLabel',
                              style: const TextStyle(
                                color: Color(0xFF34495A),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                isThreeLine: true,
                onLongPress:canWrite && !selectionMode
                  ?()=>setState((){selectionMode=true;selectedNoteIds.add(d.id);})
                  :null,
                onTap:canSelect
                  ?()=>setState(() {
                    if(selected){selectedNoteIds.remove(d.id);}
                    else{selectedNoteIds.add(d.id);}
                  })
                  :()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>
                    FieldNoteDetail(note:d,canEdit:v['senderUid']==currentUid||admin,isAdmin:admin))),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _removeSelectedNotes() async {
    final targets=selectedNoteIds.toList();
    if(targets.isEmpty)return;
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:const Text('تأكيد إزالة الملاحظات'),
      content:Text('ستتم إزالة ${targets.length} ملاحظة من قائمتك فقط، ولن تُحذف من صندوق بقية المستلمين. هل تريد المتابعة؟'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),
        FilledButton(style:FilledButton.styleFrom(backgroundColor:Colors.red),
          onPressed:()=>Navigator.pop(c,true),child:const Text('إزالة')),
      ],
    ));
    if(yes!=true||!mounted)return;
    try{
      for(var start=0;start<targets.length;start+=450){
        final batch=db.batch();
        for(final noteId in targets.skip(start).take(450)){
          batch.update(db.collection('field_notes').doc(noteId),
            {'hiddenFor':FieldValue.arrayUnion([uid])});
        }
        await batch.commit();
      }
      if(!mounted)return;
      setState((){selectedNoteIds.clear();selectionMode=false;});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('تمت إزالة ${targets.length} ملاحظة من قائمتك.')));
    }on FirebaseException catch(e){
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('تعذرت إزالة الملاحظات (${e.code}). تحقق من نشر قواعد Firestore المحدّثة.')));
    }catch(e){
      if(!mounted)return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('حدث خطأ غير متوقع أثناء إزالة الملاحظات: $e')));
    }
  }

  Future<void> compose() async {
    final snap=await db.collection('field_note_templates').where('active',isEqualTo:true).get();
    if (!mounted) return;
    if (snap.docs.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('لا توجد نماذج بعد. اطلب من مدير الموقع إضافة نموذج.'))); return; }
    final searchController=TextEditingController();
    final t=await showModalBottomSheet<QueryDocumentSnapshot<Map<String,dynamic>>>(context:context,isScrollControlled:true,
      builder:(sheetContext)=>StatefulBuilder(builder:(sheetContext,refresh){
        final query=_normalizeTemplateSearchText(searchController.text.trim());
        final matches=snap.docs.where((doc){
          final data=doc.data();
          final fields=(data['fields'] as List? ?? []).whereType<Map>()
              .map((field)=>'${field['label']??''} ${field['key']??''}').join(' ');
          final keywords=(data['keywords'] as List? ?? []).join(' ');
          final searchable=_normalizeTemplateSearchText([
            data['title']??'',data['description']??'',data['bodyTemplate']??'',fields,keywords,
          ].join(' '));
          if(query.isEmpty)return true;
          return query.split(RegExp(r'\s+')).every(searchable.contains);
        }).toList();
        return SafeArea(child:Padding(
          padding:EdgeInsets.only(bottom:MediaQuery.of(sheetContext).viewInsets.bottom),
          child:Column(mainAxisSize:MainAxisSize.min,children:[
            const ListTile(title:Text('اختر نموذج الملاحظة')),
            Padding(padding:const EdgeInsets.fromLTRB(16,0,16,12),child:TextField(
              controller:searchController,
              onChanged:(_)=>refresh((){}),
              textInputAction:TextInputAction.search,
              decoration:InputDecoration(
                hintText:'ابحث بالعنوان أو الوصف أو كلمة مفتاحية...',
                prefixIcon:const Icon(Icons.search),
                suffixIcon:searchController.text.isEmpty?null:IconButton(
                  icon:const Icon(Icons.close),onPressed:(){searchController.clear();refresh((){});}),
                border:const OutlineInputBorder(),
              ),
            )),
            Flexible(child:matches.isEmpty
              ?const Padding(padding:EdgeInsets.all(24),child:Text('لا توجد نماذج مطابقة لبحثك.'))
              :ListView(shrinkWrap:true,children:matches.map((d)=>ListTile(
                title:Text(d.data()['title']??''),
                subtitle:Text(d.data()['description']??''),
                onTap:()=>Navigator.pop(sheetContext,d),
              )).toList())),
          ]),
        ));
      }));
    searchController.dispose();
    if(t==null||!mounted)return;
    final data=t.data();
    final fields=_orderedPreviewTemplateFields((data['fields'] as List? ?? []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
    final controllers=<String,TextEditingController>{};
    for(final f in fields){controllers[f['key']]=TextEditingController();}
    final roleDescriptorEnabled=data['roleDescriptorEnabled']==true;
    final roleLabelController=TextEditingController();
    final roleNameController=TextEditingController();
    final form=GlobalKey<FormState>();
    final title=TextEditingController(text:data['title']??'');
    final result=await showDialog<Map<String,String>>(context:context,builder:(c)=>AlertDialog(
      title:Text(data['title']??'تفاصيل الملاحظة'),
      content:SizedBox(width:double.maxFinite,child:Form(key:form,child:SingleChildScrollView(child:Column(children:[
        if(roleDescriptorEnabled) ...[
          TextFormField(controller:roleLabelController,
            decoration:const InputDecoration(labelText:'المسمى أو وصف الموقع',hintText:'مثال: موظف أمن قسم الجراحة العامة / نساء'),
            validator:(v)=>(v==null||v.trim().isEmpty)?'يرجى كتابة المسمى أو وصف الموقع':null),
          const SizedBox(height:9),
          TextFormField(controller:roleNameController,
            decoration:const InputDecoration(labelText:'اسم الشخص',hintText:'مثال: مدحت الخوالدة'),
            validator:(v)=>(v==null||v.trim().isEmpty)?'يرجى كتابة اسم الشخص':null),
          const SizedBox(height:9),
        ],
        ...fields.map((f)=>Padding(padding:const EdgeInsets.only(bottom:9),child:TextFormField(
          controller:controllers[f['key']],minLines:f['multiline']==true?2:1,maxLines:f['multiline']==true?4:1,
          decoration:InputDecoration(labelText:f['label']??'البيان',
            hintText:(f['example']??'').toString().isEmpty?'أدخل '+(f['label']??'المعلومة').toString():(f['example']??'').toString(),
            helperText:(f['instruction']??'').toString().isEmpty?'يرجى إدخال '+(f['label']??'المعلومة').toString()+' بشكل صحيح':(f['instruction']??'').toString(),
            border:const OutlineInputBorder()),
          validator:f['required']==true?(v)=>(v==null||v.trim().isEmpty)?'مطلوب':null:null))),
        TextField(controller:title,decoration:const InputDecoration(labelText:'عنوان الملاحظة')),
        const SizedBox(height:8),
        Row(children:[
          Expanded(child:OutlinedButton.icon(onPressed:()=>ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('الإدخال الصوتي سيتوفر لاحقاً.'))),icon:const Icon(Icons.mic_none),label:const Text('الصوت لاحقاً'))),
          Expanded(child:OutlinedButton.icon(onPressed:()=>ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('الكاميرا ستتوفر لاحقاً.'))),icon:const Icon(Icons.camera_alt_outlined),label:const Text('الكاميرا لاحقاً'))),
        ])
      ])))),
      actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),
        FilledButton(onPressed:()=>form.currentState?.validate()==true?Navigator.pop(c,{
          for(final e in controllers.entries)e.key:e.value.text.trim(),
          if(roleDescriptorEnabled)_roleLabelKey:roleLabelController.text.trim(),
          if(roleDescriptorEnabled)_roleNameKey:roleNameController.text.trim(),
        }):null,child:const Text('متابعة'))]));
    final finalTitle=title.text.trim();
    for(final c in controllers.values){c.dispose();}
    roleLabelController.dispose();roleNameController.dispose();title.dispose();
    if(result==null||!mounted)return;
    var body=data['bodyTemplate'] as String? ?? '';
    for(final f in fields){final k=f['key'] as String;final label=(f['label']??k).toString();
      final value=(result[k]??'').trim().isEmpty?'غير محدد':result[k]!;
      body=body.replaceAll('{{$k}}',value);body=body.replaceAll('{{$label}}',value);}
    if(body.trim().isEmpty){body=fields.map((f)=>(f['label']??f['key']).toString()+': '+(result[f['key']]??'')).join('\n');}
    final noteTitle=finalTitle.isEmpty?(data['title']??'ملاحظة ميدانية'):finalTitle;
    var reportValues=Map<String,String>.from(result);
    var reportTitle=noteTitle;
    String composeBody(Map<String,String> values) {
      var text=data['bodyTemplate'] as String? ?? '';
      for(final field in fields) {
        final key=field['key'] as String;
        final label=(field['label']??key).toString();
        final value=(values[key]??'').trim().isEmpty?'غير محدد':values[key]!;
        text=text.replaceAll('{{$key}}',value);
        text=text.replaceAll('{{$label}}',value);
      }
      if(text.trim().isEmpty) {
        text=fields.map((field)=>(field['label']??'').toString()+': '+(values[field['key']]??'')).join('\n');
      }
      return text;
    }
    var reportBody=composeBody(reportValues);
    final previewTime=DateTime.now();
    final senderProfile=await db.collection('users').doc(uid).get();
    final previewSenderName=(senderProfile.data()?['displayName']??'مستخدم').toString().trim();
    if(!mounted)return;
    while(mounted) {
      final screenSize=MediaQuery.of(context).size;
      final confirmed=await showDialog<bool>(
        context:context,
        builder:(dialogContext)=>Dialog(
          insetPadding:EdgeInsets.symmetric(
            horizontal:screenSize.width*0.075,
            vertical:screenSize.height*0.075,
          ),
          clipBehavior:Clip.antiAlias,
          child:SizedBox(
            width:screenSize.width*0.85,
            height:screenSize.height*0.85,
            child:Column(children:[
              Container(
                width:double.infinity,
                padding:const EdgeInsets.symmetric(horizontal:16,vertical:13),
                color:const Color(0xFF082B55),
                child:const Text('معاينة التقرير قبل الإرسال',
                  textAlign:TextAlign.center,
                  style:TextStyle(color:Colors.white,fontSize:17,fontWeight:FontWeight.bold)),
              ),
              Expanded(
                child:SingleChildScrollView(
                  child:Container(
                    color:Colors.white,
                    padding:const EdgeInsets.all(16),
                    child:DefaultTextStyle(
                      style:const TextStyle(
                        color:Colors.black,
                        fontFamily:'IBM Plex Sans Arabic',
                        fontSize:15,
                        height:1.65,
                        fontWeight:FontWeight.bold,
                      ),
                      child:Column(
                        crossAxisAlignment:CrossAxisAlignment.stretch,
                        children:[
                          const Text('مستشفى الزرقاء الحكومي الجديد',
                            textAlign:TextAlign.center,
                            style:TextStyle(color:Colors.black,fontSize:18,fontWeight:FontWeight.bold)),
                          const Text('شركة الصخرة للخدمات والاستشارات الأمنية',
                            textAlign:TextAlign.center,
                            style:TextStyle(color:Colors.black,fontSize:16,fontWeight:FontWeight.bold)),
                          const SizedBox(height:12),
                          Text(reportTitle,textAlign:TextAlign.center,
                            style:const TextStyle(color:Colors.black,fontSize:20,fontWeight:FontWeight.bold)),
                          const SizedBox(height:10),
                          Text('اليوم: '+const ['الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت','الأحد'][previewTime.weekday-1]),
                          Text('التاريخ: '+DateFormat('yyyy/MM/dd').format(previewTime)),
                          Text('الوقت: '+DateFormat('HH:mm').format(previewTime)),
                          const Divider(color:Colors.black54,height:22),
                          if(roleDescriptorEnabled && _roleDescriptorFromValues(reportValues).isNotEmpty) ...[
                            Text(_roleDescriptorFromValues(reportValues),
                              style:const TextStyle(color:Colors.black,fontSize:16,fontWeight:FontWeight.bold)),
                            const SizedBox(height:10),
                          ],
                          if(fields.any((field)=>_templatePreviewFieldGroup(field)==1)) ...[
                            const Text('المعلومات الرئيسية والبيانات',
                              style:TextStyle(color:Colors.black,fontSize:16,fontWeight:FontWeight.bold)),
                            const Divider(color:Colors.black54,height:10,thickness:1.2),
                            ...fields.where((field)=>_templatePreviewFieldGroup(field)==1).map((field)=>Padding(
                              padding:const EdgeInsets.symmetric(vertical:3),
                              child:Text((field['label']??'').toString()+': '+(reportValues[field['key']]??'غير محدد'),
                                style:const TextStyle(color:Colors.black,fontSize:16,fontWeight:FontWeight.bold)),
                            )),
                          ],
                          if(fields.any((field)=>_templatePreviewFieldGroup(field)==2)) ...[
                            const Divider(color:Colors.black54,height:18),
                            const Text('البيانات التفصيلية',
                              style:TextStyle(color:Colors.black,fontSize:16,fontWeight:FontWeight.bold)),
                            ...fields.where((field)=>_templatePreviewFieldGroup(field)==2).map((field)=>Padding(
                              padding:const EdgeInsets.symmetric(vertical:3),
                              child:Text((field['label']??'').toString()+': '+(reportValues[field['key']]??'غير محدد'),
                                style:const TextStyle(color:Colors.black,fontSize:15,fontWeight:FontWeight.bold)),
                            )),
                          ],
                          const Divider(color:Colors.black54,height:22),
                          Text(reportBody,
                            style:const TextStyle(color:Colors.black,fontSize:16,height:1.8,fontWeight:FontWeight.bold)),
                          const SizedBox(height:12),
                          Text('المرسل: ${previewSenderName.isEmpty?'مستخدم':previewSenderName}',
                            style:const TextStyle(color:Colors.black,fontSize:16,fontWeight:FontWeight.bold)),
                          const Text('المستلمون: سيتم تحديدهم في الخطوة التالية',
                            style:TextStyle(color:Colors.black,fontSize:14,fontWeight:FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding:const EdgeInsets.fromLTRB(12,8,12,12),
                child:Row(children:[
                  Expanded(child:OutlinedButton(
                    onPressed:()=>Navigator.pop(dialogContext,false),
                    child:const Text('تعديل البيانات'))),
                  const SizedBox(width:10),
                  Expanded(child:FilledButton(
                    onPressed:()=>Navigator.pop(dialogContext,true),
                    child:const Text('اعتماد ومتابعة'))),
                ]),
              ),
            ]),
          ),
        ),
      );
      if(confirmed==true) break;
      if(!mounted)return;
      final editRoleLabel=TextEditingController(text:reportValues[_roleLabelKey]??'');
      final editRoleName=TextEditingController(text:reportValues[_roleNameKey]??'');
      final editControllers=<String,TextEditingController>{
        for(final field in fields)
          field['key'] as String:TextEditingController(text:reportValues[field['key']]??'')
      };
      final editTitle=TextEditingController(text:reportTitle);
      final edited=await showDialog<Map<String,String>>(context:context,builder:(editContext)=>AlertDialog(
        title:const Text('تعديل بيانات التقرير'),
        content:SizedBox(width:double.maxFinite,child:SingleChildScrollView(child:Column(children:[
          TextField(controller:editTitle,decoration:const InputDecoration(labelText:'عنوان التقرير')),
          if(roleDescriptorEnabled) ...[
            TextField(controller:editRoleLabel,decoration:const InputDecoration(labelText:'المسمى أو وصف الموقع')),
            TextField(controller:editRoleName,decoration:const InputDecoration(labelText:'اسم الشخص')),
          ],
          ...fields.map((field)=>Padding(padding:const EdgeInsets.only(top:10),child:TextField(
            controller:editControllers[field['key']],minLines:field['multiline']==true?2:1,
            maxLines:field['multiline']==true?4:1,
            decoration:InputDecoration(labelText:field['label']??'البيان',
              helperText:field['instruction']??'',hintText:field['example']??''),
          ))),
        ]))),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(editContext),child:const Text('إلغاء')),
          FilledButton(onPressed:()=>Navigator.pop(editContext,{
            '__title__':editTitle.text.trim(),
            if(roleDescriptorEnabled)_roleLabelKey:editRoleLabel.text.trim(),
            if(roleDescriptorEnabled)_roleNameKey:editRoleName.text.trim(),
            for(final entry in editControllers.entries)entry.key:entry.value.text.trim()
          }),child:const Text('حفظ التعديلات')),
        ]));
      for(final controller in editControllers.values){controller.dispose();}
      editRoleLabel.dispose();editRoleName.dispose();
      editTitle.dispose();
      if(edited==null)return;
      reportTitle=edited['__title__']??reportTitle;
      edited.remove('__title__');
      reportValues=edited;
      reportBody=composeBody(reportValues);
    }
    if(!mounted)return;
    await sendNote(reportTitle,reportBody,t.id,data['title']??'',reportValues,fields,data['bodyTemplate']??'');
  }

  Future<void> sendNote(String title,String body,String templateId,String templateTitle,Map<String,String> values,List<Map<String,dynamic>> fieldDefinitions,String bodyTemplate) async {
    if(uid.isEmpty){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر تحديد حساب المرسل. أعد تسجيل الدخول ثم حاول مجدداً.')));return;}
    try{
    final users=await db.collection('users').where('status',isEqualTo:'active').get();
    final eligible=users.docs.where((u)=>u.id!=uid&&['admin','supervisor'].contains(u.data()['role'])).toList();
    final supervisors=eligible.where((u)=>u.data()['role']=='supervisor').toList();
    final selected=<String>{};
    const allSupervisors='__ALL_SUPERVISORS__';
    final choice=await showDialog<List<String>>(context:context,builder:(c)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(
      title:const Text('تحديد المستلمين'),
      content:SizedBox(width:double.maxFinite,height:390,child:Column(children:[
        CheckboxListTile(value:selected.contains(allSupervisors),title:const Text('جميع المشرفين'),
          subtitle:Text('إرسال نسخة لكل المشرفين النشطين ('+supervisors.length.toString()+')'),
          onChanged:(v)=>refresh(() {
            selected.clear();
            if(v==true) selected.add(allSupervisors);
          })),
        const Divider(),
        Expanded(child:ListView(children:eligible.map((u)=>CheckboxListTile(enabled:selected.contains(u.id)||selected.contains(allSupervisors)||selected.length<5,value:selected.contains(u.id),
          title:Text(u.data()['displayName']??'مستخدم'),subtitle:Text(u.data()['role']=='admin'?'مدير الموقع':'مشرف'),
          onChanged:(v)=>refresh((){
            if(v==true){
              if(u.data()['role']=='admin'){selected..clear()..add(u.id);}
              else {selected.remove(allSupervisors);selected.removeWhere((id)=>eligible.any((x)=>x.id==id&&x.data()['role']=='admin'));selected.add(u.id);}
            } else {selected.remove(u.id);}
          }))).toList())),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('إلغاء')),
        FilledButton(onPressed:selected.isEmpty?null:()=>Navigator.pop(c,selected.toList()),child:const Text('إرسال'))])));
    if(choice==null||choice.isEmpty||!mounted)return;
    final broadcast=choice.contains(allSupervisors);
    final ids=broadcast?<String>[]:choice;
    final profile=await db.collection('users').doc(uid).get();
    final senderProfile=profile.data()??<String,dynamic>{};
    final senderRole=(senderProfile['role']??'').toString();
    if(senderProfile['status']!='active'||!['admin','supervisor'].contains(senderRole)){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر الإرسال: حساب المرسل غير نشط أو لا يملك دورًا مخولًا.')));
      return;
    }
    final names=broadcast?['جميع المشرفين']:eligible.where((u)=>ids.contains(u.id)).map((u)=>u.data()['displayName']??'مستخدم').toList();
    final ref=db.collection('field_notes').doc();
    await ref.set({'noteId':ref.id,'title':title,'body':body,'templateId':templateId,'templateTitle':templateTitle,
      'fieldValues':values,'fieldDefinitions':fieldDefinitions,'bodyTemplate':bodyTemplate,
      'roleDescriptorEnabled':values.containsKey(_roleLabelKey)&&values.containsKey(_roleNameKey),
      'senderUid':uid,'senderName':profile.data()?['displayName']??'مستخدم',
      'senderRole':senderRole,'recipientMode':broadcast?'all_supervisors':'selected',
      'recipientUids':ids,'recipientNames':names,
      'createdAt':FieldValue.serverTimestamp(),'updatedAt':FieldValue.serverTimestamp()});
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم إرسال الملاحظة بنجاح وظهرت في المرسلة.')));
    }on FirebaseException catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('لم يتم إرسال الملاحظة (${e.code}). لم تُحفظ في قاعدة البيانات.')));
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('لم يتم إرسال الملاحظة بسبب خطأ غير متوقع: $e')));
    }
  }
}

String _normalizeTemplateSearchText(String value) {
  return value.toLowerCase()
      .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
      .replaceAll('أ','ا').replaceAll('إ','ا').replaceAll('آ','ا')
      .replaceAll('ى','ي').replaceAll('ة','ه')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

class FieldTemplateManager extends StatelessWidget {
  const FieldTemplateManager({super.key});
  @override
  Widget build(BuildContext context)=>Scaffold(backgroundColor:const Color(0xFFF7F9FC),appBar:const InternalScreenAppBar(title:'إدارة نماذج الملاحظات'),
    floatingActionButton:FloatingActionButton.extended(onPressed:()=>edit(context),icon:const Icon(Icons.add),label:const Text('إضافة نموذج')),
    body:StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:FirebaseFirestore.instance.collection('field_note_templates').orderBy('title').snapshots(),builder:(c,s){
      if(!s.hasData)return const Center(child:CircularProgressIndicator());
      return ListView(children:s.data!.docs.map((d)=>ListTile(title:Text(d.data()['title']??''),subtitle:Text(d.data()['description']??''),
        trailing:PopupMenuButton<String>(onSelected:(v)=>v=='edit'?edit(context,d):delete(context,d),itemBuilder:(_)=>const [
          PopupMenuItem(value:'edit',child:Text('تعديل')),PopupMenuItem(value:'delete',child:Text('حذف'))]))).toList());
    }));

  static Future<void> edit(BuildContext context,[QueryDocumentSnapshot<Map<String,dynamic>>? old]) async {
    final d=old?.data()??{};
    final title=TextEditingController(text:d['title']??''),desc=TextEditingController(text:d['description']??''),
      labels=TextEditingController(text:((d['fields'] as List? ?? []).whereType<Map>().map((e)=>e['label']??'').join('، '))),
      instructions=TextEditingController(text:((d['fields'] as List? ?? []).whereType<Map>().map((e)=>e['instruction']??'').join('، '))),
      examples=TextEditingController(text:((d['fields'] as List? ?? []).whereType<Map>().map((e)=>e['example']??'').join('، '))),
      keywords=TextEditingController(text:((d['keywords'] as List? ?? []).join('، '))),
      body=TextEditingController(text:d['bodyTemplate']??'');
    var roleDescriptorEnabled=d['roleDescriptorEnabled']==true;
    final ok=await showDialog<bool>(context:context,builder:(c)=>StatefulBuilder(builder:(c,refresh)=>AlertDialog(title:Text(old==null?'نموذج جديد':'تعديل النموذج'),
      content:SizedBox(width:double.maxFinite,child:SingleChildScrollView(child:Column(children:[
        TextField(controller:title,decoration:const InputDecoration(labelText:'اسم النموذج')),
        TextField(controller:desc,decoration:const InputDecoration(labelText:'وصف مختصر')),
        CheckboxListTile(
          value:roleDescriptorEnabled,
          contentPadding:EdgeInsets.zero,
          controlAffinity:ListTileControlAffinity.leading,
          title:const Text('يتطلب تحديد مسمى حر واسم شخص'),
          subtitle:const Text('مثال: موظف أمن قسم الجراحة العامة / نساء: مدحت الخوالدة'),
          onChanged:(value)=>refresh(()=>roleDescriptorEnabled=value==true),
        ),
        TextField(controller:labels,decoration:const InputDecoration(labelText:'أسماء الحقول الأساسية',helperText:'اكتب أسماء الحقول مفصولة بعلامة ، مثال: اسم المصاب، العمر، منطقة السكن، الموقع، عدد المرافقين')),
        TextField(controller:instructions,decoration:const InputDecoration(labelText:'تعليمات كل حقل بالترتيب',helperText:'اكتب تعليمات مفصولة بعلامة ، وبنفس ترتيب الحقول')),
        TextField(controller:examples,decoration:const InputDecoration(labelText:'أمثلة لكل حقل بالترتيب',helperText:'اكتب أمثلة مفصولة بعلامة ، وبنفس ترتيب الحقول')),
        TextField(controller:keywords,decoration:const InputDecoration(labelText:'كلمات مفتاحية للبحث',helperText:'مثال: دهس، إصابة، طوارئ')),
        TextField(controller:body,minLines:4,maxLines:8,decoration:const InputDecoration(labelText:'الصياغة الداخلية الجاهزة',helperText:'استخدم أسماء الحقول بين قوسين مزدوجين، مثال: {{اسم المصاب}} و{{العمر}}')),
      ]))),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),
        FilledButton(onPressed:()=>Navigator.pop(c,title.text.trim().isNotEmpty&&labels.text.trim().isNotEmpty),child:const Text('حفظ'))])));
    if(ok==true&&context.mounted){
      final names=labels.text.split('،').map((e)=>e.trim()).where((e)=>e.isNotEmpty).toList();
      const keys=['name','age','residence','event_location','event_time','condition','companions','details'];
      final fs=<Map<String,dynamic>>[];
      final instructionList=instructions.text.split('،').map((e)=>e.trim()).toList();
      final exampleList=examples.text.split('،').map((e)=>e.trim()).toList();
      for(var i=0;i<names.length;i++){fs.add({
        'key':i<keys.length?keys[i]:'field_'+(i+1).toString(),'label':names[i],
        'instruction':i<instructionList.length?instructionList[i]:'',
        'example':i<exampleList.length?exampleList[i]:'',
        'required':false,'multiline':names[i].contains('تفاصيل')||names[i].contains('حالة')
      });}
      final payload={'title':title.text.trim(),'description':desc.text.trim(),'fields':fs,
        'roleDescriptorEnabled':roleDescriptorEnabled,
        'keywords':keywords.text.split('،').map((e)=>e.trim()).where((e)=>e.isNotEmpty).toList(),'bodyTemplate':body.text.trim(),'active':true,'updatedAt':FieldValue.serverTimestamp(),
        if(old==null)'createdAt':FieldValue.serverTimestamp(),'createdBy':FirebaseAuth.instance.currentUser?.uid};
      final col=FirebaseFirestore.instance.collection('field_note_templates');
      if(old==null){await col.add(payload);}else{await old.reference.update(payload);}
    }
    title.dispose();desc.dispose();labels.dispose();instructions.dispose();examples.dispose();keywords.dispose();body.dispose();
  }
  static Future<void> delete(BuildContext context,QueryDocumentSnapshot<Map<String,dynamic>> doc) async {
    final yes=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('حذف النموذج؟'),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('حذف'))]));
    if(yes==true)await doc.reference.delete();
  }
}

class FieldNoteDetail extends StatefulWidget {
  const FieldNoteDetail({super.key,required this.note,required this.canEdit, this.isAdmin = false});
  final QueryDocumentSnapshot<Map<String,dynamic>> note;
  final bool canEdit;
  final bool isAdmin;
  @override
  State<FieldNoteDetail> createState()=>_FieldNoteDetailState();
}
class _FieldNoteDetailState extends State<FieldNoteDetail>{
  final comment=TextEditingController();bool busy=false;
  late Map<String,dynamic> noteData;
  @override
  void initState(){
    super.initState();
    noteData=Map<String,dynamic>.from(widget.note.data());
    WidgetsBinding.instance.addPostFrameCallback((_) => _recordViewed());
  }

  Future<void> _recordViewed() async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final ownerUid = (noteData['senderUid'] ?? '').toString();
    if (uid.isEmpty || uid == ownerUid) return;
    final viewRef = widget.note.reference.collection('views').doc(uid);
    try {
      final existing = await viewRef.get();
      if (existing.exists) return;
      await viewRef.set({
        'viewerUid': uid,
        'viewedAt': FieldValue.serverTimestamp(),
      });
      await MessageReactions.notifyViewed(
        contentRef: widget.note.reference,
        ownerUid: ownerUid,
        contentLabel: 'التقرير الميداني',
      );
    } catch (_) {
      // Reading the note remains available even if the receipt cannot be saved.
    }
  }
  @override
  void dispose(){comment.dispose();super.dispose();}

  String _shapeArabic(String value) => ArabicReshaper.instance.reshape(value);

  DateTime _noteDate(Map<String,dynamic> data) =>
      data['createdAt'] is Timestamp
          ? (data['createdAt'] as Timestamp).toDate().toLocal()
          : DateTime.now();

  String _arabicWeekday(DateTime date) => const ['الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت','الأحد'][date.weekday - 1];

  String _fieldLabel(Map<String,dynamic> data, String key) {
    for (final field in (data['fieldDefinitions'] as List? ?? []).whereType<Map>()) {
      if (field['key']?.toString() == key) return (field['label'] ?? key).toString();
    }
    return key;
  }

  String _normalizedFieldLabel(String label) => label
      .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll(RegExp(r'\s+'), '')
      .trim();

  String _roleDescriptor(Map<String, dynamic> data) =>
      _roleDescriptorFromValues((data['fieldValues'] as Map? ?? {}).cast<String, dynamic>());

  bool _isAutomaticDateField(String label) {
    final value = _normalizedFieldLabel(label);
    return value == 'اليوم' || value == 'التاريخ' || value == 'الوقت' ||
        value.contains('تاريخالتقرير') || value.contains('وقتالقرير');
  }

  int _mainFieldOrder(String label) {
    final value = _normalizedFieldLabel(label);
    if (value.contains('الاسم') || value.startsWith('اسم') ||
        value.contains('اسمالمصاب') || value.contains('اسمالشخص') ||
        value.contains('اسمالمريض')) return 0;
    if (value.contains('منطقةالسكن') || value.contains('مكانالسكن') ||
        value == 'السكن' || value == 'المنطقة') return 1;
    if (value == 'العمر' || value.contains('عمر')) return 2;
    if (value.contains('عددالمرافقين') || value.contains('المرافقين')) return 3;
    return 4;
  }

  List<MapEntry<String, dynamic>> _orderedEntries(
    Map<String, dynamic> data, int group,
  ) {
    final values = (data['fieldValues'] as Map? ?? {});
    final entries = values.entries.where((entry) {
      final label = _fieldLabel(data, entry.key.toString());
      if (entry.key.toString() == _roleLabelKey || entry.key.toString() == _roleNameKey) return false;
      if (_isAutomaticDateField(label)) return false;
      if (group == 0) return false;
      if (group == 1) return _mainFieldOrder(label) < 4;
      return _mainFieldOrder(label) == 4;
    }).map((entry) => MapEntry(entry.key.toString(), entry.value)).toList();
    if (group == 1) {
      entries.sort((a, b) => _mainFieldOrder(_fieldLabel(data, a.key))
          .compareTo(_mainFieldOrder(_fieldLabel(data, b.key))));
    }
    return entries;
  }

  String _reportText(Map<String,dynamic> data) {
    final date = _noteDate(data);
    return <String>[
      'مستشفى الزرقاء الحكومي الجديد',
      'شركة الصخرة للخدمات والاستشارات الأمنية',
      '',
      (data['title'] ?? 'تقرير ملاحظة ميدانية').toString(),
      'اليوم: ${_arabicWeekday(date)}',
      'التاريخ: ${DateFormat('yyyy/MM/dd').format(date)}',
      'الوقت: ${DateFormat('HH:mm').format(date)}',
      '',
      if (_roleDescriptor(data).isNotEmpty) _roleDescriptor(data),
      if (_orderedEntries(data, 1).isNotEmpty) ...[
        'المعلومات الرئيسية والبيانات:',
        'ــــــــــــــــــــــــــــــــــــــــ',
        ..._orderedEntries(data, 1).map((entry) => '${_fieldLabel(data, entry.key)}: ${entry.value}'),
      ],
      if (_orderedEntries(data, 2).isNotEmpty) ...[
        'البيانات التفصيلية:',
        ..._orderedEntries(data, 2).map((entry) => '${_fieldLabel(data, entry.key)}: ${entry.value}'),
      ],
      '',
      'تفاصيل الملاحظة:',
      (data['body'] ?? '').toString(),
      '',
      'المرسل: ${data['senderName'] ?? ''}',
      'المستلمون: ${(data['recipientNames'] as List? ?? []).join('، ')}',
    ].join('\n');
  }

  String _fileBaseName(Map<String,dynamic> data) {
    final safe = (data['title'] ?? 'field_note').toString()
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\u0600-\u06FF]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(_noteDate(data));
    return '${safe.isEmpty ? 'field_note' : safe}_$stamp';
  }

  Future<File> _createPdf(Map<String,dynamic> data) async {
    final regular = await PdfGoogleFonts.iBMPlexSansArabicRegular();
    final bold = await PdfGoogleFonts.iBMPlexSansArabicBold();
    final date = _noteDate(data);
    final pdf = pw.Document();
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (_) => [
        pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Text(_shapeArabic('مستشفى الزرقاء الحكومي الجديد'),
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: bold, fontSize: 18, color: PdfColors.black)),
              pw.SizedBox(height: 4),
              pw.Text(_shapeArabic('شركة الصخرة للخدمات والاستشارات الأمنية'),
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: bold, fontSize: 13, color: PdfColors.black)),
              pw.SizedBox(height: 12),
              pw.Container(height: 1.2, color: PdfColors.black),
              pw.SizedBox(height: 12),
              pw.Text(_shapeArabic((data['title'] ?? 'تقرير ملاحظة ميدانية').toString()),
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(font: bold, fontSize: 19, color: PdfColors.black)),
              pw.SizedBox(height: 12),
              pw.Text(_shapeArabic('اليوم: ${_arabicWeekday(date)}'),
                style: pw.TextStyle(font: bold, fontSize: 12, color: PdfColors.black)),
              pw.Text(_shapeArabic('التاريخ: ${DateFormat('yyyy/MM/dd').format(date)}'),
                style: pw.TextStyle(font: bold, fontSize: 12, color: PdfColors.black)),
              pw.Text(_shapeArabic('الوقت: ${DateFormat('HH:mm').format(date)}'),
                style: pw.TextStyle(font: bold, fontSize: 11, color: PdfColors.black)),
              pw.SizedBox(height: 10),
              if (_roleDescriptor(data).isNotEmpty) ...[
                pw.Text(_shapeArabic(_roleDescriptor(data)),
                  style: pw.TextStyle(font: bold, fontSize: 13, color: PdfColors.black)),
                pw.SizedBox(height: 8),
              ],
              if (_orderedEntries(data, 1).isNotEmpty) ...[
                pw.Text(_shapeArabic('المعلومات الرئيسية والبيانات'),
                  style: pw.TextStyle(font: bold, fontSize: 14, color: PdfColors.black)),
                pw.SizedBox(height: 4),
                pw.Container(height: 1, color: PdfColors.black),
                pw.SizedBox(height: 6),
                ..._orderedEntries(data, 1).map((entry) => pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 3),
                  child: pw.Text(_shapeArabic('${_fieldLabel(data, entry.key)}: ${entry.value}'),
                    style: pw.TextStyle(font: bold, fontSize: 13, color: PdfColors.black)),
                )),
                pw.SizedBox(height: 8),
              ],
              if (_orderedEntries(data, 2).isNotEmpty) ...[
                pw.Text(_shapeArabic('البيانات التفصيلية'),
                  style: pw.TextStyle(font: bold, fontSize: 13, color: PdfColors.black)),
                pw.SizedBox(height: 4),
                pw.Container(height: 0.8, color: PdfColors.grey600),
                pw.SizedBox(height: 6),
                ..._orderedEntries(data, 2).map((entry) => pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 3),
                  child: pw.Text(_shapeArabic('${_fieldLabel(data, entry.key)}: ${entry.value}'),
                    style: pw.TextStyle(font: bold, fontSize: 12, color: PdfColors.black)),
                )),
                pw.SizedBox(height: 8),
              ],
              pw.Text(_shapeArabic('تفاصيل الملاحظة'),
                style: pw.TextStyle(font: bold, fontSize: 14, color: PdfColors.black)),
              pw.SizedBox(height: 6),
              pw.Text(_shapeArabic((data['body'] ?? '').toString()),
                style: pw.TextStyle(font: bold, fontSize: 13, lineSpacing: 5, color: PdfColors.black)),
              pw.SizedBox(height: 14),
              pw.Container(height: 0.8, color: PdfColors.grey600),
              pw.SizedBox(height: 8),
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 1.1),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Text(_shapeArabic('المرسل: ${data['senderName'] ?? ''}'),
                      style: pw.TextStyle(font: bold, fontSize: 14, color: PdfColors.black)),
                    pw.SizedBox(height: 6),
                    pw.Text(_shapeArabic('المستلمون: ${(data['recipientNames'] as List? ?? []).join('، ')}'),
                      style: pw.TextStyle(font: bold, fontSize: 12, color: PdfColors.black)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ));
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory('${dir.path}/الملاحظات_الميدانية');
    if (!await folder.exists()) await folder.create(recursive: true);
    final file = File('${folder.path}/${_fileBaseName(data)}.pdf');
    await file.writeAsBytes(await pdf.save(), flush: true);
    return file;
  }

  Future<File> _createTxt(Map<String,dynamic> data) async {
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory('${dir.path}/الملاحظات_الميدانية');
    if (!await folder.exists()) await folder.create(recursive: true);
    final file = File('${folder.path}/${_fileBaseName(data)}.txt');
    await file.writeAsString(_reportText(data), flush: true);
    return file;
  }

  Future<void> _saveExport(String format) async {
    try {
      final data = noteData;
      final file = format == 'pdf' ? await _createPdf(data) : await _createTxt(data);
      final path = await FilePicker.platform.saveFile(
        dialogTitle: format == 'pdf' ? 'حفظ الملاحظة بصيغة PDF' : 'حفظ الملاحظة بصيغة TXT',
        fileName: file.uri.pathSegments.last,
        type: FileType.custom,
        allowedExtensions: [format],
        bytes: await file.readAsBytes(),
      );
      if (path != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم حفظ الملف بصيغة ${format.toUpperCase()} في الموقع الذي اخترته.')),
        );
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر تجهيز الملف أو حفظه. حاول مرة أخرى.')),
      );
    }
  }

  Future<void> _shareExport(String format) async {
    try {
      final data = noteData;
      final file = format == 'pdf' ? await _createPdf(data) : await _createTxt(data);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: format == 'pdf' ? 'application/pdf' : 'text/plain')],
        text: 'ملاحظة ميدانية: ${data['title'] ?? ''}',
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذرت مشاركة الملف. حاول مرة أخرى.')),
      );
    }
  }

  Future<void> _shareWhatsApp() async {
    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(_reportText(noteData))}');
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح واتساب. تأكد من تثبيته على الهاتف.')),
        );
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح واتساب على هذا الهاتف.')),
      );
    }
  }

  Future<void> _exportAction(String action) async {
    switch (action) {
      case 'save_pdf': await _saveExport('pdf'); break;
      case 'save_txt': await _saveExport('txt'); break;
      case 'share_pdf': await _shareExport('pdf'); break;
      case 'share_txt': await _shareExport('txt'); break;
      case 'whatsapp': await _shareWhatsApp(); break;
    }
  }

  Future<void> editNote() async {
    final data=widget.note.data();
    final title=TextEditingController(text:data['title']??'');
    final definitions=(data['fieldDefinitions'] as List? ?? [])
        .whereType<Map>().map((item)=>Map<String,dynamic>.from(item)).toList();
    final values=Map<String,String>.from(
      (data['fieldValues'] as Map? ?? {}).map((key,value)=>MapEntry(key.toString(),value.toString())));
    final controllers=<String,TextEditingController>{
      for(final field in definitions)
        field['key'] as String:TextEditingController(text:values[field['key']]??'')
    };
    final roleDescriptorEnabled=data['roleDescriptorEnabled']==true;
    final roleLabelController=TextEditingController(text:values[_roleLabelKey]??'');
    final roleNameController=TextEditingController(text:values[_roleNameKey]??'');
    final bodyController=TextEditingController(text:data['body']??'');
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:const Text('تعديل بيانات التقرير'),
      content:SizedBox(width:double.maxFinite,child:SingleChildScrollView(child:Column(children:[
        TextField(controller:title,decoration:const InputDecoration(labelText:'عنوان التقرير')),
        if(roleDescriptorEnabled) ...[
          TextField(controller:roleLabelController,decoration:const InputDecoration(labelText:'المسمى أو وصف الموقع')),
          TextField(controller:roleNameController,decoration:const InputDecoration(labelText:'اسم الشخص')),
        ],
        if(definitions.isNotEmpty)...definitions.map((field)=>Padding(
          padding:const EdgeInsets.only(top:10),child:TextField(
            controller:controllers[field['key']],minLines:field['multiline']==true?2:1,
            maxLines:field['multiline']==true?4:1,
            decoration:InputDecoration(labelText:field['label']??'البيان',
              helperText:field['instruction']??'',hintText:field['example']??''),
          ))),
        if(definitions.isEmpty)TextField(controller:bodyController,minLines:6,maxLines:12,
          decoration:const InputDecoration(labelText:'نص الملاحظة')),
      ]))),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),
        FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('حفظ التعديل')),
      ],
    ));
    if(ok==true){
      var body=bodyController.text.trim();
      final template=data['bodyTemplate'] as String? ?? '';
      if(roleDescriptorEnabled){
        values[_roleLabelKey]=roleLabelController.text.trim();
        values[_roleNameKey]=roleNameController.text.trim();
      }
      if(definitions.isNotEmpty){
        body=template;
        for(final field in definitions){
          final key=field['key'] as String;
          final label=(field['label']??key).toString();
          final value=(controllers[key]?.text.trim().isNotEmpty==true)?controllers[key]!.text.trim():'غير محدد';
          values[key]=controllers[key]?.text.trim()??'';
          body=body.replaceAll('{{$key}}',value);
          body=body.replaceAll('{{$label}}',value);
        }
        if(body.trim().isEmpty){
          body=definitions.map((field)=>(field['label']??'').toString()+': '+(values[field['key']]??'')).join('\n');
        }
      }
      await widget.note.reference.update({
        'title':title.text.trim(),'body':body,'fieldValues':values,
        'updatedAt':FieldValue.serverTimestamp(),
      });
      if(mounted)setState(()=>noteData={...noteData,'title':title.text.trim(),'body':body,'fieldValues':values});
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم تحديث بيانات التقرير.')));
    }
    title.dispose();bodyController.dispose();
    roleLabelController.dispose();roleNameController.dispose();
    for(final controller in controllers.values){controller.dispose();}
  }

  Future<void> send()async{
    final text=comment.text.trim();if(text.isEmpty||busy)return;setState(()=>busy=true);
    try{
      final uid=FirebaseAuth.instance.currentUser!.uid;
      final p=await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final ref=widget.note.reference.collection('comments').doc();
      await ref.set({'commentId':ref.id,'senderUid':uid,'senderName':p.data()?['displayName']??'مستخدم',
        'senderRole':p.data()?['role']??'','body':text,'createdAt':FieldValue.serverTimestamp()});
      comment.clear();
    }finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context){
    final d=noteData;
    return Scaffold(backgroundColor:const Color(0xFFF7F9FC),appBar:InternalScreenAppBar(title:'تفاصيل الملاحظة',actions:[
      if(widget.isAdmin) PopupMenuButton<String>(
        tooltip:'تصدير ومشاركة',
        onSelected:_exportAction,
        itemBuilder:(_)=>const [
          PopupMenuItem(value:'save_pdf',child:ListTile(leading:Icon(Icons.picture_as_pdf_outlined),title:Text('حفظ PDF'))),
          PopupMenuItem(value:'save_txt',child:ListTile(leading:Icon(Icons.text_snippet_outlined),title:Text('حفظ TXT'))),
          PopupMenuDivider(),
          PopupMenuItem(value:'share_pdf',child:ListTile(leading:Icon(Icons.share_outlined),title:Text('مشاركة PDF'))),
          PopupMenuItem(value:'share_txt',child:ListTile(leading:Icon(Icons.description_outlined),title:Text('مشاركة TXT'))),
          PopupMenuItem(value:'whatsapp',child:ListTile(leading:Icon(Icons.chat_outlined),title:Text('إرسال النص عبر واتساب'))),
        ],
      ),
      if(widget.canEdit)IconButton(tooltip:'تعديل الملاحظة',icon:const Icon(Icons.edit_outlined),onPressed:editNote)
    ]),body:Column(children:[
      Expanded(child:ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('مستشفى الزرقاء الحكومي الجديد',textAlign:TextAlign.center,
            style:TextStyle(color:Colors.black,fontSize:19,fontWeight:FontWeight.bold)),
          const Text('شركة الصخرة للخدمات والاستشارات الأمنية',textAlign:TextAlign.center,
            style:TextStyle(color:Colors.black,fontSize:16,fontWeight:FontWeight.bold)),
          const SizedBox(height:10),
          Text(d['title']??'تقرير ملاحظة ميدانية',textAlign:TextAlign.center,
            style:const TextStyle(color:Colors.black,fontSize:22,fontWeight:FontWeight.bold)),
          const SizedBox(height:12),
          if(d['createdAt'] is Timestamp)
            Text('اليوم: '+_arabicWeekday((d['createdAt'] as Timestamp).toDate().toLocal())+
              '     التاريخ: '+DateFormat('yyyy/MM/dd').format((d['createdAt'] as Timestamp).toDate().toLocal())+
              '     الوقت: '+DateFormat('HH:mm').format((d['createdAt'] as Timestamp).toDate().toLocal()),
              textAlign:TextAlign.center,style:const TextStyle(color:Colors.black,fontSize:15,fontWeight:FontWeight.bold)),
          const Divider(height:24,thickness:1.2,color:Colors.black),
          const SizedBox(height:14),
          if(_roleDescriptor(d).isNotEmpty) ...[
            Text(_roleDescriptor(d),
              style:const TextStyle(color:Colors.black,fontSize:16,fontWeight:FontWeight.bold)),
            const SizedBox(height:8),
          ],
          if(_orderedEntries(d,1).isNotEmpty) ...[
            const Text('المعلومات الرئيسية والبيانات',
              style:TextStyle(color:Colors.black,fontSize:16,fontWeight:FontWeight.bold)),
            const Divider(height:12,thickness:1.2,color:Colors.black),
            ..._orderedEntries(d,1).map((entry)=>Padding(
              padding:const EdgeInsets.symmetric(vertical:5),
              child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                SizedBox(width:112,child:Text(_fieldLabel(d,entry.key),
                  style:const TextStyle(color:Colors.black,fontSize:14,fontWeight:FontWeight.bold))),
                const Text(':  ',style:TextStyle(color:Colors.black,fontWeight:FontWeight.bold)),
                Expanded(child:Text(entry.value.toString(),
                  style:const TextStyle(color:Colors.black,fontSize:15,height:1.6,fontWeight:FontWeight.bold))),
              ]),
            )),
          ],
          if(_orderedEntries(d,2).isNotEmpty) ...[
            const Divider(height:22),
            const Text('البيانات التفصيلية',
              style:TextStyle(color:Colors.black,fontSize:16,fontWeight:FontWeight.bold)),
            ..._orderedEntries(d,2).map((entry)=>Padding(
              padding:const EdgeInsets.symmetric(vertical:4),
              child:Text(_fieldLabel(d,entry.key)+': '+entry.value.toString(),
                style:const TextStyle(color:Colors.black,fontSize:15,fontWeight:FontWeight.bold)),
            )),
          ],
          const Divider(height:22),
          const Text('تفاصيل الملاحظة',style:TextStyle(color:Colors.black,fontSize:16,fontWeight:FontWeight.bold)),
          const SizedBox(height:7),
          Container(width:double.infinity,padding:const EdgeInsets.all(12),
            decoration:BoxDecoration(color:Colors.grey.shade100,borderRadius:BorderRadius.circular(10)),
            child:Text(d['body']??'',style:const TextStyle(color:Colors.black,fontSize:16,height:1.9,fontWeight:FontWeight.bold))),
          const Divider(height:26),
          Container(
            width:double.infinity,
            padding:const EdgeInsets.all(12),
            decoration:BoxDecoration(
              color:Colors.white,
              borderRadius:BorderRadius.circular(10),
              border:Border.all(color:Colors.black54,width:1),
            ),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text('المرسل: '+(d['senderName']??''),
                style:const TextStyle(color:Colors.black,fontSize:16,fontWeight:FontWeight.bold)),
              const SizedBox(height:6),
              Text('المستلمون: '+((d['recipientNames'] as List? ?? []).join('، ')),
                style:const TextStyle(color:Colors.black,fontSize:14,fontWeight:FontWeight.bold)),
            ]),
          ),
          
        ]))),
        MessageReactions(
          contentRef: widget.note.reference,
          ownerUid: (d['senderUid'] ?? '').toString(),
          contentLabel: 'التقرير الميداني',
          canReact: FirebaseAuth.instance.currentUser?.uid != (d['senderUid'] ?? '').toString(),
        ),
        const SizedBox(height:12),const Text('الردود والتعليقات',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
        StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:widget.note.reference.collection('comments').orderBy('createdAt').snapshots(),builder:(c,s){
          if(!s.hasData)return const Center(child:CircularProgressIndicator());
          return Column(children:s.data!.docs.map((x){final v=x.data();return Card(child:ListTile(title:Text(v['senderName']??'مستخدم'),subtitle:Text((v['body']??'')+'\n'+(v['createdAt'] is Timestamp?DateFormat('yyyy/MM/dd HH:mm').format((v['createdAt'] as Timestamp).toDate().toLocal()):''))));}).toList());
        }),
      ])),
      SafeArea(child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
        Expanded(child:TextField(controller:comment,minLines:1,maxLines:3,decoration:const InputDecoration(hintText:'اكتب رداً أو تعليقاً للمرسل...',border:OutlineInputBorder()))),
        IconButton.filled(onPressed:busy?null:send,icon:const Icon(Icons.send)),
      ]))),
    ]));
  }
}
