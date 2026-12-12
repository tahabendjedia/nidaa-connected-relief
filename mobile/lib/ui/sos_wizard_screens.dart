import 'package:flutter/material.dart';

class SosNeedChoice {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final String category; // MED | WAT | FOD | SHL
  final String defaultCondition;
  final int defaultSeverity;

  const SosNeedChoice({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.category,
    required this.defaultCondition,
    required this.defaultSeverity,
  });
}

const kSosNeeds = <SosNeedChoice>[
  SosNeedChoice(
    id: 'TRAPPED',
    title: 'محاصر',
    subtitle: 'أنا أو أحد معي عالق ولا نستطيع الخروج',
    icon: Icons.warning_amber_rounded,
    category: 'MED',
    defaultCondition: 'TRAPPED',
    defaultSeverity: 3,
  ),
  SosNeedChoice(
    id: 'MED',
    title: 'إسعاف',
    subtitle: 'جريح أو مريض يحتاج علاجاً',
    icon: Icons.medical_services_outlined,
    category: 'MED',
    defaultCondition: 'ILL',
    defaultSeverity: 3,
  ),
  SosNeedChoice(
    id: 'WAT',
    title: 'ماء',
    subtitle: 'لا يوجد ماء صالح للشرب',
    icon: Icons.water_drop_outlined,
    category: 'WAT',
    defaultCondition: 'NONE',
    defaultSeverity: 2,
  ),
  SosNeedChoice(
    id: 'FOD',
    title: 'غذاء',
    subtitle: 'نحتاج طعاماً',
    icon: Icons.restaurant_outlined,
    category: 'FOD',
    defaultCondition: 'NONE',
    defaultSeverity: 2,
  ),
  SosNeedChoice(
    id: 'SHL',
    title: 'مأوى',
    subtitle: 'لا مكان آمناً للمبيت',
    icon: Icons.night_shelter_outlined,
    category: 'SHL',
    defaultCondition: 'NONE',
    defaultSeverity: 2,
  ),
];

class SosDraftPayload {
  final String category;
  final int severity;
  final int peopleCount;
  final String condition;
  final String note;
  final double lat;
  final double lon;
  final int accuracyMeters;
  final int fixAgeSeconds;

  const SosDraftPayload({
    required this.category,
    required this.severity,
    required this.peopleCount,
    required this.condition,
    required this.note,
    required this.lat,
    required this.lon,
    required this.accuracyMeters,
    required this.fixAgeSeconds,
  });
}

/// M0-03 -> M0-04 -> M0-05 clean 2-step SOS flow matching the Family App design.
class SosWizardScreen extends StatefulWidget {
  final double initialLat;
  final double initialLon;
  final int initialAccuracyMeters;
  final int initialFixAgeSeconds;
  final Future<({double lat, double lon, int acc, int age})?> Function()
      onRefreshGps;
  final Future<void> Function(SosDraftPayload draft) onSubmitSos;

  const SosWizardScreen({
    super.key,
    required this.initialLat,
    required this.initialLon,
    required this.initialAccuracyMeters,
    required this.initialFixAgeSeconds,
    required this.onRefreshGps,
    required this.onSubmitSos,
  });

  @override
  State<SosWizardScreen> createState() => _SosWizardScreenState();
}

class _SosWizardScreenState extends State<SosWizardScreen> {
  int _step = 1; // 1 = Need, 2 = Details, 3 = Saved
  SosNeedChoice _selectedNeed = kSosNeeds.first;
  int _peopleCount = 1;
  int _severity = 3;
  String _condition = 'TRAPPED';
  bool _showManualCoords = false;
  bool _isLocating = false;
  bool _isSubmitting = false;

  late final TextEditingController _noteCtrl;
  late final TextEditingController _latCtrl;
  late final TextEditingController _lonCtrl;
  late int _accuracyMeters;
  late int _fixAgeSeconds;

  @override
  void initState() {
    super.initState();
    _noteCtrl = TextEditingController();
    _latCtrl = TextEditingController(
      text: widget.initialLat.toStringAsFixed(5),
    );
    _lonCtrl = TextEditingController(
      text: widget.initialLon.toStringAsFixed(5),
    );
    _accuracyMeters = widget.initialAccuracyMeters;
    _fixAgeSeconds = widget.initialFixAgeSeconds;
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _latCtrl.dispose();
    _lonCtrl.dispose();
    super.dispose();
  }

  void _selectNeed(SosNeedChoice need) {
    setState(() {
      _selectedNeed = need;
      _severity = need.defaultSeverity;
      _condition = need.defaultCondition;
    });
  }

  Future<void> _refreshGps() async {
    if (_isLocating) return;
    setState(() => _isLocating = true);
    try {
      final fix = await widget.onRefreshGps();
      if (fix != null && mounted) {
        setState(() {
          _latCtrl.text = fix.lat.toStringAsFixed(5);
          _lonCtrl.text = fix.lon.toStringAsFixed(5);
          _accuracyMeters = fix.acc;
          _fixAgeSeconds = fix.age;
        });
      }
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      final lat = double.tryParse(_latCtrl.text.trim()) ?? 0.0;
      final lon = double.tryParse(_lonCtrl.text.trim()) ?? 0.0;
      final note = _noteCtrl.text.trim();
      final truncated = note.length > 60 ? note.substring(0, 60) : note;

      await widget.onSubmitSos(
        SosDraftPayload(
          category: _selectedNeed.category,
          severity: _severity,
          peopleCount: _peopleCount,
          condition: _condition,
          note: truncated,
          lat: lat,
          lon: lon,
          accuracyMeters: _accuracyMeters,
          fixAgeSeconds: _fixAgeSeconds,
        ),
      );
      if (mounted) setState(() => _step = 3);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_step == 3) {
      return _buildSavedScreen(context);
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: SafeArea(
        child: Column(
          children: [
            _buildWizardHeader(context),
            Expanded(
              child: _step == 1 ? _buildStep1Need() : _buildStep2Details(),
            ),
            _buildBottomAction(),
          ],
        ),
      ),
    );
  }

  Widget _buildWizardHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        children: [
          Row(
            children: [
              InkWell(
                onTap: () {
                  if (_step == 2) {
                    setState(() => _step = 1);
                  } else {
                    Navigator.of(context).pop();
                  }
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: const Icon(Icons.chevron_left, size: 22),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _step == 1 ? 'ما الذي تحتاجه؟' : 'تفاصيل قليلة',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      _step == 1
                          ? 'الخطوة 1 من 2'
                          : 'الخطوة 2 من 2 • ${_selectedNeed.title}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD32F2F),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: _step == 2
                        ? const Color(0xFFD32F2F)
                        : const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStep1Need() {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      itemCount: kSosNeeds.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = kSosNeeds[index];
        final selected = item.id == _selectedNeed.id;
        return InkWell(
          onTap: () => _selectNeed(item),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: selected ? const Color(0xFFFEF2F2) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? const Color(0xFFD32F2F)
                    : const Color(0xFFE2E8F0),
                width: selected ? 1.8 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFFFEE2E2)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    item.icon,
                    color: selected
                        ? const Color(0xFFD32F2F)
                        : const Color(0xFF334155),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check_circle,
                    color: Color(0xFFD32F2F),
                    size: 22,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStep2Details() {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [
        const Text(
          'كم شخصاً معك؟',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton.filledTonal(
                onPressed: _peopleCount > 1
                    ? () => setState(() => _peopleCount--)
                    : null,
                icon: const Icon(Icons.remove),
              ),
              Text(
                '$_peopleCount أشخاص',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              IconButton.filledTonal(
                onPressed: _peopleCount < 50
                    ? () => setState(() => _peopleCount++)
                    : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'ما مدى الخطورة؟',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _buildSeverityOption(1, 'بسيطة', const Color(0xFF16A34A)),
            const SizedBox(width: 8),
            _buildSeverityOption(2, 'خطيرة', const Color(0xFFD97706)),
            const SizedBox(width: 8),
            _buildSeverityOption(3, 'تهدد الحياة', const Color(0xFFD32F2F)),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          'الحالة',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            _conditionChip('NONE', 'سليم'),
            _conditionChip('INJURED', 'مصاب'),
            _conditionChip('ILL', 'مريض'),
            _conditionChip('TRAPPED', 'محاصر'),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.check_circle,
                    color: Color(0xFF16A34A),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'موقعك يُضاف تلقائياً',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          'دقة ±$_accuracyMeters م • منذ $_fixAgeSeconds ث',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'تحديث GPS',
                    onPressed: _isLocating ? null : _refreshGps,
                    icon: _isLocating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.my_location, color: Color(0xFF0A4B78)),
                  ),
                  IconButton(
                    tooltip: 'تعديل يدوي',
                    onPressed: () =>
                        setState(() => _showManualCoords = !_showManualCoords),
                    icon: Icon(
                      _showManualCoords ? Icons.expand_less : Icons.edit_location_alt_outlined,
                      color: const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              if (_showManualCoords) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _latCtrl,
                        textDirection: TextDirection.ltr,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'خط العرض (Lat)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _lonCtrl,
                        textDirection: TextDirection.ltr,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'خط الطول (Lon)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _noteCtrl,
          maxLength: 60,
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.white,
            hintText: 'ملاحظة قصيرة (اختياري)',
            prefixIcon: const Icon(Icons.chat_bubble_outline, size: 18),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSeverityOption(int value, String label, Color dotColor) {
    final selected = _severity == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _severity = value),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFEFF6FF) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? const Color(0xFF0A4B78)
                  : const Color(0xFFE2E8F0),
              width: selected ? 1.8 : 1,
            ),
          ),
          child: Column(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: const Color(0xFF0F172A),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _conditionChip(String value, String label) {
    final selected = _condition == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _condition = value),
      selectedColor: const Color(0xFFEFF6FF),
    );
  }

  Widget _buildBottomAction() {
    final isStep1 = _step == 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: isStep1
                ? const Color(0xFF0A4B78)
                : const Color(0xFFD32F2F),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: _isSubmitting
              ? null
              : () {
                  if (isStep1) {
                    setState(() => _step = 2);
                  } else {
                    _submit();
                  }
                },
          child: Text(
            isStep1
                ? 'التالي'
                : (_isSubmitting ? 'جاري الحفظ…' : 'إرسال النداء'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }

  Widget _buildSavedScreen(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              const Spacer(),
              Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(
                  color: Color(0xFF15803D),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check, color: Colors.white, size: 40),
              ),
              const SizedBox(height: 18),
              const Text(
                'حُفظ نداؤك',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'يتنقل وحده عبر الهواتف القريبة. لا تحتاج لفعل شيء.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Column(
                  children: [
                    _TimelineRow(
                      title: 'محفوظ على هاتفك',
                      subtitle: 'الآن',
                      done: true,
                    ),
                    _TimelineRow(
                      title: 'يتنقل عبر الهواتف',
                      subtitle: 'جاهز للمناولة عند الاقتراب من أي هاتف',
                      active: true,
                    ),
                    _TimelineRow(
                      title: 'وصل إلى اللجنة',
                      subtitle: 'في انتظار التأكيد الموقّع',
                    ),
                    _TimelineRow(
                      title: 'فريق في الطريق',
                      subtitle: 'سيظهر هنا تلقائياً عند التعيين',
                      isLast: true,
                    ),
                  ],
                ),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0A4B78),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text(
                    'العودة إلى الرئيسية',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool done;
  final bool active;
  final bool isLast;

  const _TimelineRow({
    required this.title,
    required this.subtitle,
    this.done = false,
    this.active = false,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    final Color dotColor = done
        ? const Color(0xFF15803D)
        : (active ? const Color(0xFF0A4B78) : const Color(0xFFCBD5E1));

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: done || active ? dotColor : Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: dotColor, width: 2),
              ),
              child: done
                  ? const Icon(Icons.check, size: 14, color: Colors.white)
                  : null,
            ),
            if (!isLast)
              Container(
                width: 2,
                height: 28,
                color: const Color(0xFFE2E8F0),
              ),
          ],
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: done || active
                        ? const Color(0xFF0F172A)
                        : const Color(0xFF94A3B8),
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
