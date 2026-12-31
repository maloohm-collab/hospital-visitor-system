import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import '../widgets/internal_screen_app_bar.dart';

class AppGuideScreen extends StatefulWidget {
  const AppGuideScreen({super.key, required this.userRole});
  final String userRole;

  @override
  State<AppGuideScreen> createState() => _AppGuideScreenState();
}

class _GuideEntry {
  const _GuideEntry(this.question, this.answer);
  final String question;
  final String answer;
}

class _AppGuideScreenState extends State<AppGuideScreen> {
  static const navy = Color(0xFF082B55);
  static const teal = Color(0xFF087E78);
  final FlutterTts _tts = FlutterTts();
  int? _speakingIndex;
  bool _ttsReady = false;
  String? _ttsInitializationError;
  late final Future<void> _ttsInitialization;
  late final List<_GuideEntry> _entries;

  String get _roleName => switch (widget.userRole) {
    'admin' => 'مدير الموقع',
    'supervisor' => 'المشرف',
    _ => 'ضابط الأمن',
  };

  @override
  void initState() {
    super.initState();
    _entries = _content(widget.userRole);
    _ttsInitialization = _configureTts();
  }

  Future<void> _configureTts() async {
    _tts.setCompletionHandler(() {
      if (mounted) setState(() => _speakingIndex = null);
    });
    _tts.setCancelHandler(() {
      if (mounted) setState(() => _speakingIndex = null);
    });
    _tts.setErrorHandler((message) {
      if (mounted) {
        setState(() {
          _speakingIndex = null;
          _ttsInitializationError = message;
        });
      }
    });

    try {
      await _tts.awaitSpeakCompletion(true);
      await _tts.setVolume(1.0);
      final arabicAvailable = await _tts.isLanguageAvailable('ar');
      if (arabicAvailable != true) {
        throw StateError('محرك تحويل النص إلى كلام لا يوفّر صوتاً عربياً مثبتاً على الجهاز.');
      }
      await _tts.setLanguage('ar');
      await _tts.setSpeechRate(0.46);
      await _tts.setPitch(1.0);
      _ttsReady = true;
      _ttsInitializationError = null;
    } catch (error) {
      _ttsReady = false;
      _ttsInitializationError = error.toString();
    }
  }

  Future<void> _speak(int index) async {
    if (_speakingIndex == index) {
      await _tts.stop();
      if (mounted) setState(() => _speakingIndex = null);
      return;
    }

    try {
      await _ttsInitialization;
      if (!_ttsReady) {
        throw StateError(_ttsInitializationError ??
            'محرك القراءة الصوتية العربية غير جاهز.');
      }
      await _tts.stop();
      await _tts.setVolume(1.0);
      if (mounted) setState(() => _speakingIndex = index);
      final result = await _tts.speak(
        '${_entries[index].question}. ${_entries[index].answer}',
      );
      if (result != 1) {
        throw StateError('لم يبدأ محرك تحويل النص إلى كلام القراءة.');
      }
    } catch (error) {
      if (mounted) {
        setState(() => _speakingIndex = null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تعذرت القراءة الصوتية. تحقق من تفعيل محرك تحويل النص إلى كلام وتثبيت الصوت العربي من إعدادات الجهاز. التفاصيل: $error',
            ),
            duration: const Duration(seconds: 6),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F7FB),
      appBar: const InternalScreenAppBar(title: 'كيف يعمل التطبيق؟'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: navy,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(children: [
                  Icon(Icons.menu_book_rounded, color: Color(0xFFE8CB84), size: 27),
                  SizedBox(width: 10),
                  Expanded(child: Text('دليل الاستخدام والأسئلة الشائعة', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900))),
                ]),
                const SizedBox(height: 9),
                Text('هذا الدليل مخصص لحساب $_roleName. اضغط على أي سؤال لعرض الشرح، واستخدم زر الاستماع لقراءة الإجابة صوتياً.',
                  style: const TextStyle(color: Colors.white, height: 1.7, fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(height: 15),
          ...List.generate(_entries.length, (index) {
            final item = _entries[index];
            final speaking = _speakingIndex == index;
            return Card(
              margin: const EdgeInsets.only(bottom: 9),
              child: ExpansionTile(
                key: PageStorageKey('${widget.userRole}_guide_$index'),
                tilePadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 3),
                childrenPadding: const EdgeInsets.fromLTRB(15, 0, 15, 14),
                iconColor: teal,
                collapsedIconColor: navy,
                title: Text(item.question, style: const TextStyle(color: navy, fontWeight: FontWeight.w800, fontSize: 14)),
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(item.answer, textAlign: TextAlign.justify,
                      style: const TextStyle(color: Color(0xFF40566B), fontSize: 13, height: 1.85)),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => _speak(index),
                      icon: Icon(speaking ? Icons.stop_circle_outlined : Icons.volume_up_rounded),
                      label: Text(speaking ? 'إيقاف القراءة' : 'استمع للإجابة'),
                      style: OutlinedButton.styleFrom(foregroundColor: teal),
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 5),
          const Text('ملاحظة: تظهر الوظائف بحسب صلاحيات الحساب، وقد تختلف بعض الخيارات باختلاف حالة البيانات والاتصال.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF68798A), fontSize: 11, height: 1.6)),
        ],
      ),
    );
  }

  static List<_GuideEntry> _content(String role) {
    if (role == 'security_officer') return const [
      _GuideEntry('ما الذي يظهر في الشاشة الرئيسية؟', 'تعرض الشاشة بطاقة الحساب والاسم والدور والشفت، والشريط الإخباري، ثم مجموعات الخدمات المتاحة لضابط الأمن. ومن الشريط السفلي تصل إلى الزيارات والوارد وحسابي والتواصل المباشر وعن التطبيق.'),
      _GuideEntry('كيف أطلع على التعليمات الثابتة؟', 'افتح خدمة التعليمات الثابتة من الخدمات الرئيسية لقراءة التعليمات المعتمدة. هذه الصفحة للاطلاع، ولا يتيح حساب ضابط الأمن تعديل التعليمات أو حذفها.'),
      _GuideEntry('كيف أسجل مباشرة العمل وأغيّر الموقع؟', 'افتح مباشرة العمل، واختر موقعك ثم اضغط مباشرة العمل. عند الانتقال إلى موقع آخر أنهِ الموقع الحالي أولاً ثم اختر الموقع الجديد وباشر فيه. إنهاء الموقع لا يعني إنهاء المناوبة؛ استخدم إنهاء المناوبة عند انتهاء دوامك.'),
      _GuideEntry('أين أجد كشوف المناوبات؟', 'افتح كشوف المناوبات للاطلاع على الكشوف المنشورة والحالية والسابقة، ويمكنك البحث بحسب الشفت أو التاريخ وحفظ الكشف أو مشاركته بالخيارات المتاحة في الشاشة.'),
      _GuideEntry('كيف أرفع تقريراً رسمياً؟', 'من التقارير الرسمية أنشئ تقرير حادث أو ملاحظة أمنية، واكتب عنواناً واضحاً وتفاصيل الواقعة والإجراء المتخذ، وحدد الأولوية والجهة المستلمة ثم أرسل التقرير. تابع حالته من تقاريري الرسمية.'),
      _GuideEntry('ما الفرق بين إرسال بلاغ وملاحظة موقع العمل؟', 'إرسال بلاغ يستخدم للمراسلات والملاحظات العامة مع الإدارة والمشرفين. أما ملاحظات مواقع العمل فترتبط بموقع مباشرتك النشط وتوثق ملاحظة تخص ذلك الموقع، وتظهر لدى المستلمين المحددين.'),
      _GuideEntry('كيف أرسل ملاحظة مرتبطة بموقع عملي؟', 'يجب أن تكون مباشرتك نشطة وأن يكون لك موقع عمل حالي. افتح ملاحظات مواقع العمل، اكتب الملاحظة وحدد المستلمين ثم احفظها. يمكنك مراجعة ملاحظاتك السابقة ومتابعة عدد من قرأها.'),
      _GuideEntry('كيف أسجل مخالفة في الكراج؟', 'افتح مخالفات الكراجات، أدخل رقم اللوحة والموقع ونوع المخالفة والتفاصيل وحدد المستلم. بعد الحفظ يفتح واتساب برسالة جاهزة؛ عليك الضغط على إرسال داخل واتساب بنفسك.'),
      _GuideEntry('كيف أسجل دخول الزائر وخروجه؟', 'من تبويب الزيارات أدخل الطابق والقسم ورقم الغرفة وعدد الزوار ثم سجل وقت الدخول. عند انتهاء الزيارة اختر السجل المناسب وسجل الخروج، ويمكنك إضافة ملاحظات الخروج أو تعديلها قبل الحفظ.'),
      _GuideEntry('ماذا أجد في الوارد؟', 'يعرض الوارد الإشعارات والمراسلات التي تخص حسابك، مع بيانات المرسل والأولوية والتاريخ وحالة القراءة. فتح الإشعار قد ينقلك إلى الخدمة المرتبطة به. إزالة الإشعار من القائمة لا تحذف التقرير أو الرسالة الأصلية.'),
      _GuideEntry('كيف أتواصل مع موظف؟', 'افتح تواصل مباشر وابحث بالاسم أو رقم الهاتف، واستخدم الاتصال أو واتساب إذا كانت بيانات الهاتف متاحة. المراسلات الرسمية والبلاغات ترسل من الخدمة المخصصة لها.'),
      _GuideEntry('كيف أعدّل بيانات حسابي أو رمز PIN؟', 'من حسابي يمكنك تعديل البيانات والصورة والشفـت وفق الحقول المتاحة، وإعداد رمز PIN للدخول السريع على الجهاز. قفل التطبيق لا يسجل خروجك؛ أما تسجيل الخروج الكامل فينهي الجلسة ويتطلب تسجيل الدخول مجدداً.'),
    ];
    if (role == 'supervisor') return const [
      _GuideEntry('ما الخدمات الرئيسية للمشرف؟', 'تظهر للمشرف خدمات الملاحظات الميدانية، والتعليمات والمراسلات، وكشوف المناوبات، إضافة إلى الحساب والتواصل المباشر وعن التطبيق. قد تختلف العناصر المتاحة وفق الصلاحيات.'),
      _GuideEntry('كيف أراجع الملاحظات الميدانية الواردة؟', 'افتح الملاحظات الميدانية لمشاهدة الملاحظات التي وصلت إليك، وراجع تفاصيلها وبيانات مرسلها وموقعها. إذا كانت تتطلب رداً فاستخدم خيار الرد داخل الملاحظة.'),
      _GuideEntry('كيف أرسل ملاحظة ميدانية إلى مدير الموقع؟', 'من شاشة الملاحظات الميدانية أنشئ ملاحظة واكتب العنوان والمحتوى وحدد المستلم أو المستلمين المتاحين ثم أرسلها. راجع قائمة المرسلة للتأكد من حفظها وظهورها ضمن السجل.'),
      _GuideEntry('كيف أرسل تعليمات أو مراسلة للضباط؟', 'افتح التعليمات والمراسلات، واختر نوع الرسالة والمستلمين المتاحين، ثم أدخل العنوان والمحتوى والأولوية وأرسل. تابع الرسائل من الوارد والصادر بحسب تبويبات الشاشة.'),
      _GuideEntry('هل أستطيع الاطلاع على كشوف المناوبات؟', 'نعم، افتح كشوف المناوبات للاطلاع على الكشوف المنشورة والحالية والسابقة. إعداد الكشف واعتماده ونشره من صلاحيات الإدارة.'),
      _GuideEntry('كيف أتابع مواقع الضباط؟', 'تتيح صلاحيات المشرف متابعة بيانات المباشرة والمواقع وفق ما تعرضه الشاشة والصلاحيات الممنوحة لحسابك. لا تعتمد على موقع قديم؛ راجع وقت المباشرة وحالة السجل.'),
      _GuideEntry('كيف أتعامل مع الوارد؟', 'راجع الإشعارات والمراسلات الجديدة من الوارد، وافتح العنصر لقراءة التفاصيل والانتقال إلى الخدمة المرتبطة به عند توفر ذلك.'),
      _GuideEntry('كيف أتواصل مع ضابط أمن؟', 'استخدم تواصل مباشر للبحث عن الموظف والاطلاع على بيانات الاتصال المتاحة، ثم الاتصال أو فتح واتساب. استخدم المراسلات داخل التطبيق للتوجيهات التي تحتاج إلى توثيق.'),
      _GuideEntry('ما الذي أستطيع تغييره في حسابي؟', 'افتح حسابي لمراجعة بيانات ملفك وتعديل الحقول التي تسمح بها الواجهة، مثل الاسم والهاتف والصورة والشفـت بحسب الصلاحيات.'),
    ];
    return const [
      _GuideEntry('ما مسؤوليات مدير الموقع في الشاشة الرئيسية؟', 'تتيح لوحة مدير الموقع إدارة الحسابات والموظفين وطلبات الحسابات، وإعدادات التطبيق، وجدول المناوبات، والمتابعة الميدانية، والتقارير والسجلات، والملاحظات الميدانية، والتعليمات والمراسلات.'),
      _GuideEntry('كيف أراجع طلبات الحسابات؟', 'افتح طلبات الحسابات لمراجعة الطلبات المعلقة واتخاذ الإجراء المناسب وفق سياسة اعتماد الموظفين. تظهر شارة بعدد الطلبات المعلقة على بطاقة الخدمة عند وجودها.'),
      _GuideEntry('كيف أدير الموظفين؟', 'افتح إدارة الموظفين للبحث عن الحسابات ومراجعة بيانات الموظفين وحالاتهم وتصنيفاتهم المتاحة. استخدم الفلاتر والبحث لتضييق النتائج، ولا تغيّر إلا البيانات التي تسمح بها صلاحيات الإدارة.'),
      _GuideEntry('كيف أعد جدول المناوبات وأنشره؟', 'افتح جدول المناوبات لإعداد الكشف ومراجعته وتعديله واعتماده ونشره. إعداد كشوف المناوبة ونشرها مسؤولية الإدارة، وبعد النشر تصبح متاحة للمستخدمين بحسب دورهم.'),
      _GuideEntry('كيف أتابع مواقع الضباط؟', 'افتح متابعة مواقع الضباط لمراجعة بيانات المباشرة والموقع الحالي وحالة المناوبة وفق السجلات المتاحة. راجع وقت التحديث قبل اتخاذ أي إجراء.'),
      _GuideEntry('كيف أتعامل مع التقارير المرفوعة للإدارة؟', 'افتح تقارير الإدارة لمراجعة التقارير الواردة وبياناتها ومتابعة حالتها واتخاذ إجراءات المراجعة المتاحة. وتوفر خدمة أرشيف تقارير PDF الوصول إلى ملفات التقارير التي يسمح بها حسابك.'),
      _GuideEntry('كيف أتابع الملاحظات الميدانية؟', 'افتح الملاحظات الميدانية لمراجعة ما يرد من المشرفين وضباط الأمن، وإدارة الملاحظات والردود وفق الصلاحيات.'),
      _GuideEntry('كيف أرسل توجيهات أو مراسلات؟', 'افتح التعليمات والمراسلات، حدد نوع الرسالة والمستلمين، ثم اكتب العنوان والمحتوى وحدد الأولوية وأرسل. راجع الوارد والصادر لمتابعة الرسائل.'),
      _GuideEntry('كيف أدير التعليمات والشريط الإخباري؟', 'من إدارة إعدادات التطبيق تصل إلى أدوات إدارة التعليمات الثابتة والشريط الإخباري ومظهر التطبيق وفق الخيارات المتاحة. راجع النص قبل نشره لأنه قد يظهر للمستخدمين.'),
      _GuideEntry('كيف أستخدم سجل الموظفين والتقارير؟', 'افتح سجل الموظفين والتقارير لمراجعة السجلات التي تسمح بها صلاحيات الإدارة، واستخدم البحث والفلاتر المتاحة للوصول إلى الفترة أو الموظف المطلوب.'),
      _GuideEntry('كيف أحافظ على خصوصية بيانات النظام؟', 'استخدم الحساب الإداري للمهام المخولة فقط، وحافظ على سرية بيانات الدخول وبيانات الزوار والموظفين، ولا تشارك المعلومات إلا مع الأشخاص المخولين ووفق تعليمات المستشفى والجهة المشغلة.'),
    ];
  }
}
