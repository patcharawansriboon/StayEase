import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'widgets/app_sizes.dart';
class MasterTenantScreen extends StatefulWidget {
  final VoidCallback? onBack;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final Map<String, String>? tenantData;
  final String? memberId;
  final String? currentStatus;
  final VoidCallback? onRefresh;

  const MasterTenantScreen({
    super.key,
    this.onBack,
    this.onEdit,
    this.onDelete,
    this.tenantData,
    this.memberId,
    this.currentStatus,
    this.onRefresh,
  });

  @override
  State<MasterTenantScreen> createState() => MasterTenantScreenState();
}

class MasterTenantScreenState extends State<MasterTenantScreen> {
  Map<String, dynamic>? _rentalInfo;
  Map<String, String>? _personalInfo;
  String _fetchedName = '';
  String _fetchedPhone = '';
  String _fetchedAvatarUrl = '';
  String _fetchedRole = '';
  String _memberCreatedAt = '';
  bool _loading = true;
  bool _loadingPersonal = true;

  @override
  void initState() {
    super.initState();
    _fetchRentalInfo();
    _fetchPersonalInfo();
  }

  @override
  void didUpdateWidget(covariant MasterTenantScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // เปลี่ยนผู้เช่าที่เลือก → ต้องโหลดข้อมูลใหม่ (ไม่ใช้ค่าค้างจากคนก่อน)
    if (oldWidget.memberId != widget.memberId) {
      _rentalInfo = null;
      _personalInfo = null;
      _fetchedName = '';
      _fetchedPhone = '';
      _fetchedAvatarUrl = '';
      _fetchedRole = '';
      _memberCreatedAt = '';
      _fetchRentalInfo();
      _fetchPersonalInfo();
    }
  }

  /// โหลดข้อมูลใหม่ทั้งหมด (เรียกจากภายนอกเมื่อกลับมาหน้านี้)
  void refresh() {
    _fetchRentalInfo();
    _fetchPersonalInfo();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
  }

  Future<void> _fetchRentalInfo() async {
    if (widget.memberId == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (mounted) setState(() => _loading = true);
    final db = Supabase.instance.client;
    try {
      // แปลง memberId (dormitory_members.id) → user_id ก่อน
      // เพราะ tenant_rentals ใช้ member_id = auth user id
      final memberRow = await db
          .from('dormitory_members')
          .select(
              'user_id, created_at, room_id, rooms!dormitory_members_room_id_fkey(room_number)')
          .eq('id', widget.memberId!)
          .maybeSingle();
      final authUserId = memberRow?['user_id']?.toString();
      final roomNumber = memberRow?['rooms']?['room_number']?.toString() ?? '';
      final memberCreatedAt = memberRow?['created_at']?.toString() ?? '';

      Map<String, dynamic>? data;
      if (authUserId != null && authUserId.isNotEmpty) {
        data = await db
            .from('tenant_rentals')
            .select()
            .eq('member_id', authUserId)
            .maybeSingle();
      }
      // fallback: บางข้อมูลเก่าอาจผูกกับ memberId หรือผูกกับ auth user id อีกรูปแบบ
      data ??= await db
          .from('tenant_rentals')
          .select()
          .eq('member_id', widget.memberId!)
          .maybeSingle();

      if (!mounted) return;
      setState(() {
        if (data != null) {
          _rentalInfo = {
            ...?_rentalInfo,
            ...data!,
          };
          _fillPersonalFromRental(data!);
        }
        if (roomNumber.isNotEmpty) {
          _rentalInfo = {
            ...?_rentalInfo,
            'room_number': roomNumber,
          };
        }
        _memberCreatedAt = memberCreatedAt;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _fillPersonalFromRental(Map<String, dynamic> data) {
    String val(dynamic v) => v?.toString().trim() ?? '';
    String pickVal(List<String> keys) {
      for (final k in keys) {
        final v = val(data[k]);
        if (v.isNotEmpty) return v;
      }
      return '';
    }

    _personalInfo ??= {
      'idCard': '',
      'birthdate': '',
      'gender': '',
      'address': '',
      'emergencyContact': '',
      'emergencyPhone': '',
      'phone': '',
    };
    void setIfNonEmpty(String key, String value) {
      final cur = _personalInfo![key]?.toString().trim() ?? '';
      if (cur.isEmpty && value.isNotEmpty) {
        _personalInfo![key] = value;
      }
    }

    setIfNonEmpty('idCard', pickVal(['id_card', 'idCard']));
    setIfNonEmpty(
        'birthdate', pickVal(['birthdate', 'birth_date', 'birthDate']));
    setIfNonEmpty('gender', pickVal(['gender']));
    setIfNonEmpty('address', pickVal(['address']));
    setIfNonEmpty(
        'emergencyContact', pickVal(['emergency_contact', 'emergencyContact']));
    setIfNonEmpty(
        'emergencyPhone', pickVal(['emergency_phone', 'emergencyPhone']));
    setIfNonEmpty('phone', pickVal(['phone']));
  }

  Future<void> _fetchPersonalInfo() async {
    if (widget.memberId == null) {
      if (mounted) setState(() => _loadingPersonal = false);
      return;
    }
    if (mounted) setState(() => _loadingPersonal = true);
    final db = Supabase.instance.client;
    try {
      // 1) memberId (dormitory_members.id) → user_id (auth)
      final memberRow = await db
          .from('dormitory_members')
          .select('user_id')
          .eq('id', widget.memberId!)
          .maybeSingle();

      final authUserId = memberRow?['user_id']?.toString();

      // 2) ข้อมูลส่วนตัว/ติดต่อ/เอกสาร จาก tenant_rentals (ผู้เช่าบันทึกไว้)
      Map<String, dynamic>? personalData;
      final rentalCandidates = <String>[
        if (authUserId != null && authUserId.isNotEmpty) authUserId,
        widget.memberId!,
      ];

      for (final id in rentalCandidates) {
        final row = await db
            .from('tenant_rentals')
            .select(
              'id_card, birthdate, gender, address, emergency_contact, emergency_phone, phone, documents',
            )
            .eq('member_id', id)
            .maybeSingle();
        if (row != null) {
          if (personalData == null) {
            personalData = Map<String, dynamic>.from(row);
          } else {
            for (final entry in row.entries) {
              final existing = personalData[entry.key]?.toString().trim() ?? '';
              final incoming = entry.value?.toString().trim() ?? '';
              if (existing.isEmpty && incoming.isNotEmpty) {
                personalData[entry.key] = entry.value;
              }
            }
          }
          final hasCore = (personalData['id_card']?.toString().trim().isNotEmpty ?? false) ||
              (personalData['birthdate']?.toString().trim().isNotEmpty ?? false) ||
              (personalData['gender']?.toString().trim().isNotEmpty ?? false);
          if (hasCore) break;
        }
      }

      // ถ้าได้ข้อมูล เติมเข้า rental cache ด้วย
      if (personalData != null) {
        _fillPersonalFromRental(personalData);
      }

      // 3) ชื่อ-เบอร์-รูป จาก tenants หรือ roommate_invites
      final lookupId = (authUserId != null && authUserId.isNotEmpty)
          ? authUserId
          : widget.memberId!;
      var tenant = await db
          .from('tenants')
          .select('full_name, phone, avatar_url')
          .eq('id', lookupId)
          .maybeSingle();
      var isMainTenant = true;
      if (tenant == null) {
        tenant = await db
            .from('roommate_invites')
            .select('full_name, phone, avatar_url')
            .eq('id', lookupId)
            .maybeSingle();
        isMainTenant = false;
      }

      final rentalFallback = _rentalInfo;

      String pick(List<String> keys, String stateKey) {
        for (final k in keys) {
          final a = personalData?[k]?.toString().trim() ?? '';
          if (a.isNotEmpty) return a;
          final b = rentalFallback?[k]?.toString().trim() ?? '';
          if (b.isNotEmpty) return b;
        }
        return _personalInfo?[stateKey]?.toString().trim() ?? '';
      }

      if (!mounted) return;
      setState(() {
        final current = _personalInfo ?? const <String, String>{};
        _personalInfo = {
          'idCard': pick(['id_card', 'idCard'], 'idCard'),
          'birthdate':
              pick(['birthdate', 'birth_date', 'birthDate'], 'birthdate'),
          'gender': pick(['gender'], 'gender'),
          'address': pick(['address'], 'address'),
          'emergencyContact': pick(
              ['emergency_contact', 'emergencyContact'], 'emergencyContact'),
          'emergencyPhone':
              pick(['emergency_phone', 'emergencyPhone'], 'emergencyPhone'),
          'phone': (() {
            final p = personalData?['phone']?.toString().trim() ?? '';
            if (p.isNotEmpty) return p;
            final r = rentalFallback?['phone']?.toString().trim() ?? '';
            if (r.isNotEmpty) return r;
            final t = tenant?['phone']?.toString().trim() ?? '';
            if (t.isNotEmpty) return t;
            return current['phone']?.toString().trim() ?? '';
          })(),
        };
        _fetchedName = tenant?['full_name']?.toString().trim().isNotEmpty == true
            ? tenant!['full_name'].toString().trim()
            : _fetchedName;
        _fetchedPhone = (() {
          final t = tenant?['phone']?.toString().trim() ?? '';
          if (t.isNotEmpty) return t;
          final p = personalData?['phone']?.toString().trim() ?? '';
          if (p.isNotEmpty) return p;
          return _fetchedPhone;
        })();
        _fetchedAvatarUrl =
            tenant?['avatar_url']?.toString().trim().isNotEmpty == true
                ? tenant!['avatar_url'].toString().trim()
                : _fetchedAvatarUrl;
        _fetchedRole = isMainTenant ? 'ผู้เช่าหลัก' : 'Roommate';

        // รวมเอกสารจาก tenant_rentals ให้แสดงในหน้า detail
        final docs = personalData?['documents']?.toString().trim().isNotEmpty == true
            ? personalData!['documents'].toString()
            : (rentalFallback?['documents']?.toString().trim().isNotEmpty == true
                ? rentalFallback!['documents'].toString()
                : null);
        if (docs != null && docs.isNotEmpty) {
          _rentalInfo = {
            ...?_rentalInfo,
            'documents': docs,
          };
        }

        _loadingPersonal = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingPersonal = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          _buildHeader(),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildProfile(),
                  const SizedBox(height: 16),
                  _buildPersonalSection(),
                  const SizedBox(height: 12),
                  _buildRentalSection(),
                  if ((_fetchedRole.isNotEmpty
                          ? _fetchedRole
                          : (widget.tenantData?['role'] ?? '')) !=
                      'Roommate') ...[
                    const SizedBox(height: 12),
                    _buildContactSection(),
                    const SizedBox(height: 12),
                    _buildDocumentSection(),
                  ],
                    ],
                  ),
            ),
          ),
          _buildBottomButtons(),
        ],
      ),
    );
  }

  String _formatThaiDate(String raw) {
    if (raw.isEmpty) return '';
    final dt = DateTime.tryParse(raw);
    if (dt == null) return raw;
    const months = [
      'มกราคม',
      'กุมภาพันธ์',
      'มีนาคม',
      'เมษายน',
      'พฤษภาคม',
      'มิถุนายน',
      'กรกฎาคม',
      'สิงหาคม',
      'กันยายน',
      'ตุลาคม',
      'พฤศจิกายน',
      'ธันวาคม',
    ];
    final local = dt.toLocal();
    final buddhistYear = local.year + 543;
    return '${local.day} ${months[local.month - 1]} $buddhistYear';
  }

  String _personalField(String key, List<String> rentalKeys) {
    final v = _personalInfo?[key]?.toString() ?? '';
    if (v.isNotEmpty) return v;
    for (final rk in rentalKeys) {
      final rv = _rentalInfo?[rk]?.toString() ?? '';
      if (rv.isNotEmpty) return rv;
    }
    return '';
  }

  Widget _buildPersonalSection() {
    if (_loadingPersonal && _loading) {
      return _buildCard(
        title: 'ข้อมูลส่วนตัว',
        child: const Center(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFF999999),
              ),
            ),
          ),
        ),
      );
    }

    String show(String? v) =>
        (v != null && v.isNotEmpty) ? v : 'ยังไม่มีข้อมูล';
    final role = _fetchedRole.isNotEmpty
        ? _fetchedRole
        : (widget.tenantData?['role'] ?? '');
    final isRoommate = role == 'Roommate';
    final name = _fetchedName.isNotEmpty
        ? _fetchedName
        : (widget.tenantData?['name'] ?? '');
    final phone = _fetchedPhone.isNotEmpty
        ? _fetchedPhone
        : (widget.tenantData?['phone'] ?? _personalField('phone', ['phone']));
    return _buildSection(
      title: 'ข้อมูลส่วนตัว',
      rows: [
        ['ชื่อ-นามสกุล', show(name)],
        if (!isRoommate) ...[
          [
            'เลขบัตรประชาชน',
            show(_personalField('idCard', ['id_card', 'idCard']))
          ],
          [
            'วันเกิด',
            show(_personalField(
                'birthdate', ['birthdate', 'birth_date', 'birthDate']))
          ],
          ['เพศ', show(_personalField('gender', ['gender']))],
        ],
        if (isRoommate) ['เบอร์มือถือ', show(phone)],
      ],
    );
  }

  Widget _buildContactSection() {
    if (_loadingPersonal && _loading) {
      return _buildCard(
        title: 'ข้อมูลการติดต่อ',
        child: const Center(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFF999999),
              ),
            ),
          ),
        ),
      );
    }

    String show(String? v) =>
        (v != null && v.isNotEmpty) ? v : 'ยังไม่มีข้อมูล';
    final role = _fetchedRole.isNotEmpty
        ? _fetchedRole
        : (widget.tenantData?['role'] ?? '');
    final isRoommate = role == 'Roommate';
    final phone = _fetchedPhone.isNotEmpty
        ? _fetchedPhone
        : (widget.tenantData?['phone'] ??
            _personalField('phone', ['phone']));
    return _buildSection(
      title: 'ข้อมูลการติดต่อ',
      rows: [
        if (!isRoommate) ['เบอร์มือถือ', show(phone)],
        ['ที่อยู่', show(_personalField('address', ['address']))],
        ['ผู้ติดต่อฉุกเฉิน', show(_personalField('emergencyContact', ['emergency_contact', 'emergencyContact']))],
        ['เบอร์ติดต่อฉุกเฉิน', show(_personalField('emergencyPhone', ['emergency_phone', 'emergencyPhone']))],
      ],
    );
  }

  Widget _buildRentalSection() {
    if (_loading) {
      return _buildCard(
        title: 'ข้อมูลการเช่า',
        child: const Center(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF999999)),
            ),
          ),
        ),
      );
    }

    final role = _fetchedRole.isNotEmpty
        ? _fetchedRole
        : (widget.tenantData?['role'] ?? '');
    final isRoommate = role == 'Roommate';

    final building = _rentalInfo?['building']?.toString() ?? '';
    final room = _rentalInfo?['room_number']?.toString() ?? '';
    final floor = _rentalInfo?['floor']?.toString() ?? '';
    final checkIn = _rentalInfo?['check_in_date']?.toString() ?? '';
    final checkOut = _rentalInfo?['check_out_date']?.toString() ?? '';
    final deposit = _rentalInfo?['deposit']?.toString() ?? '';
    final displayCheckIn = isRoommate
        ? (_formatThaiDate(_memberCreatedAt).isNotEmpty
            ? _formatThaiDate(_memberCreatedAt)
            : (checkIn.isNotEmpty ? checkIn : 'ยังไม่มีข้อมูล'))
        : (checkIn.isNotEmpty ? checkIn : 'ยังไม่มีข้อมูล');

    final rows = <List<String>>[
      ['ห้อง', room.isNotEmpty ? room : 'ยังไม่มีข้อมูล'],
      ['วันที่เข้าพัก', displayCheckIn],
      if (!isRoommate) ...[
        ['วันที่สิ้นสุด', checkOut.isNotEmpty ? checkOut : 'ยังไม่มีข้อมูล'],
        ['เงินประกัน', deposit.isNotEmpty ? deposit : 'ยังไม่มีข้อมูล'],
      ],
    ];

    return _buildSection(title: 'ข้อมูลการเช่า', rows: rows);
  }

  Widget _buildCard({required String title, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEEEEEE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'Noto Sans Thai',
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF4181CB),
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _buildProfile() {
    final name = _fetchedName.isNotEmpty
        ? _fetchedName
        : (widget.tenantData?['name'] ?? 'พัชราวรรณ  ศรีบุญ');
    final role = _fetchedRole.isNotEmpty
        ? _fetchedRole
        : (widget.tenantData?['role'] ?? 'ผู้เช่าหลัก');
    final avatarUrl = _fetchedAvatarUrl.isNotEmpty
        ? _fetchedAvatarUrl
        : (widget.tenantData?['avatar_url']?.toString() ?? '');
    return Row(
      children: [
        CircleAvatar(
          radius: 28,
          backgroundImage: avatarUrl.isNotEmpty
              ? NetworkImage(avatarUrl)
              : const AssetImage('assets/images/user_avatar.png') as ImageProvider,
          backgroundColor: Colors.grey.shade200,
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              style: const TextStyle(
                fontFamily: 'Noto Sans Thai',
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF000000),
              ),
            ),
            const SizedBox(height: 4),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFE9F7EC),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                role,
                style: const TextStyle(
                  fontFamily: 'Noto Sans Thai',
                  fontSize: 11,
                  color: Color(0xFF4CAF50),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSection({
    required String title,
    required List<List<String>> rows,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEEEEEE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'Noto Sans Thai',
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF4181CB),
            ),
          ),
          const SizedBox(height: 10),
          ...rows.map((r) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 120,
                      child: Text(
                        r[0],
                        style: const TextStyle(
                          fontFamily: 'Noto Sans Thai',
                          fontSize: 14,
                          color: Color(0xFF999999),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        r[1],
                        style: TextStyle(
                          fontFamily: 'Noto Sans Thai',
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: r[1] == 'ยังไม่มีข้อมูล' ? const Color(0xFF999999) : const Color(0xFF000000),
                        ),
                      ),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  Widget _buildDocumentSection() {
    // เอกสารจริง (รูปแบบ "ชื่อ|url" ต่อบรรทัด) จาก tenant_rentals
    final raw = _rentalInfo?['documents']?.toString() ?? '';
    final documents = raw.isEmpty
        ? <Map<String, String>>[]
        : raw.split('\n').where((e) => e.trim().isNotEmpty).map((line) {
            final parts = line.split('|');
            return {
              'title': parts[0].trim(),
              'url': parts.length > 1 ? parts[1].trim() : '',
            };
          }).toList();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEEEEEE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'เอกสารแนบ',
            style: TextStyle(
              fontFamily: 'Noto Sans Thai',
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF4181CB),
            ),
          ),
          const SizedBox(height: 12),
          if (documents.isEmpty)
            const Text(
              'ยังไม่มีเอกสารแนบ',
              style: TextStyle(
                fontFamily: 'Noto Sans Thai',
                fontSize: 13,
                color: Color(0xFF999999),
              ),
            )
          else
            for (int i = 0; i < documents.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _buildDocRow(
                documents[i]['title'] ?? 'เอกสาร',
                documents[i]['url'] ?? '',
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildDocRow(String title, String url) {
    final canPreview = url.isNotEmpty;

    Widget thumbFallback() => Container(
          width: 44,
          height: 44,
          color: const Color(0xFFF5F5F5),
          alignment: Alignment.center,
          child: SvgPicture.asset(
            'assets/images/icon_document.svg',
            width: 24,
            height: 24,
          ),
        );

    final thumb = canPreview
        ? Image.network(
            url,
            width: 44,
            height: 44,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => thumbFallback(),
          )
        : thumbFallback();

    return GestureDetector(
      onTap: canPreview ? () => _previewDocument(title, url) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE0E0E0)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: thumb,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Noto Sans Thai',
                  fontSize: 14,
                  color: Color(0xFF000000),
                ),
              ),
            ),
            if (canPreview)
              const Icon(
                Icons.visibility_outlined,
                size: 18,
                color: Color(0xFF4F8FDB),
              ),
          ],
        ),
      ),
    );
  }

  // แสดงรูปเอกสารแบบเต็มจอ
  void _previewDocument(String title, String url) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontFamily: 'Noto Sans Thai',
                        fontSize: 14,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.pop(ctx),
                    child: const Icon(Icons.close, color: Colors.white),
                  ),
                ],
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(40),
                    child: Text(
                      'ไม่สามารถแสดงไฟล์นี้ได้',
                      style:
                          TextStyle(fontFamily: 'Noto Sans Thai', color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDeleteConfirmDialog() async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'ยืนยันการลบ',
                style: TextStyle(
                  fontFamily: 'Noto Sans Thai',
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1A1A2E),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'ข้อมูลผู้เช่าจะถูกลบถาวร\nต้องการลบหรือไม่?',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Noto Sans Thai',
                  fontSize: 13,
                  color: Color(0xFF667085),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFF4F8FDB)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      child: const Text(
                        'ยกเลิก',
                        style: TextStyle(
                          fontFamily: 'Noto Sans Thai',
                          fontSize: 14,
                          color: Color(0xFF4F8FDB),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFF0303),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      child: const Text(
                        'ลบ',
                        style: TextStyle(
                          fontFamily: 'Noto Sans Thai',
                          fontSize: 14,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true) {
      widget.onDelete?.call();
    }
  }

  Widget _buildBottomButtons() {
    final role = _fetchedRole.isNotEmpty
        ? _fetchedRole
        : (widget.tenantData?['role'] ?? '');
    final isRoommate = role == 'Roommate';

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
      child: Row(
        children: [
          if (!isRoommate) ...[
            Expanded(
              child: SizedBox(
                height: 50,
                child: OutlinedButton(
                  onPressed: widget.onEdit,
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFF4F8FDB)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'แก้ไขข้อมูล',
                    style: TextStyle(
                      fontFamily: 'Noto Sans Thai',
                      fontSize: 15,
                      color: Color(0xFF4F8FDB),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: SizedBox(
              height: 50,
              child: ElevatedButton(
                onPressed: _showDeleteConfirmDialog,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF0303),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                child: const Text(
                  'ลบผู้เช่า',
                  style: TextStyle(
                    fontFamily: 'Noto Sans Thai',
                    fontSize: 15,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 60, 16, 12),
      child: Row(
        children: [
          GestureDetector(
            onTap: widget.onBack,
            child: const Icon(
              Icons.chevron_left,
              size: kBackIconSize,
              color: Color(0xFF000000),
            ),
          ),
          const Expanded(
            child: Center(
              child: Text(
                'รายละเอียดผู้เช่า',
                style: TextStyle(
                  fontFamily: 'Noto Sans Thai',
                  fontSize: kPageTitleFontSize,
              fontWeight: FontWeight.w600,
                  color: Color(0xFF000000),
                ),
              ),
            ),
          ),
          const SizedBox(width: 24),
        ],
      ),
    );
  }
}
