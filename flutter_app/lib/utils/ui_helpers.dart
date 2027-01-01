import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';

class AppPalette {
  static const slate50 = Color(0xFFF8FAFC);
  static const slate100 = Color(0xFFF1F5F9);
  static const slate200 = Color(0xFFE2E8F0);
  static const slate400 = Color(0xFF94A3B8);
  static const slate500 = Color(0xFF64748B);
  static const slate600 = Color(0xFF475569);
  static const slate800 = Color(0xFF1E293B);
  static const slate900 = Color(0xFF0F172A);

  static const emerald50 = Color(0xFFECFDF5);
  static const emerald100 = Color(0xFFD1FAE5);
  static const emerald200 = Color(0xFFA7F3D0);
  static const emerald600 = Color(0xFF059669);
  static const emerald700 = Color(0xFF047857);
  static const teal500 = Color(0xFF14B8A6);
  static const teal700 = Color(0xFF0F766E);

  static const amber50 = Color(0xFFFFFBEB);
  static const amber100 = Color(0xFFFEF3C7);
  static const amber200 = Color(0xFFFDE68A);
  static const amber600 = Color(0xFFD97706);
  static const amber700 = Color(0xFFB45309);

  static const violet50 = Color(0xFFF5F3FF);
  static const violet200 = Color(0xFFDDD6FE);
  static const violet600 = Color(0xFF7C3AED);
  static const violet700 = Color(0xFF6D28D9);
  static const indigo600 = Color(0xFF4F46E5);
  static const indigo700 = Color(0xFF4338CA);
}

class AppColors {
  final bool isDark;
  final Color bg;
  final Color card;
  final Color cardAlt;
  final Color border;
  final Color divider;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color inputFill;
  final Color pillBg;
  final Color emeraldBg;
  final Color emeraldBorder;
  final Color emeraldText;
  final Color amberBg;
  final Color amberBorder;
  final Color amberText;
  final Color violetBg;
  final Color violetBorder;
  final Color violetText;
  final Color dangerBg;
  final Color dangerBorder;
  final Color dangerText;

  const AppColors({
    required this.isDark,
    required this.bg,
    required this.card,
    required this.cardAlt,
    required this.border,
    required this.divider,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.inputFill,
    required this.pillBg,
    required this.emeraldBg,
    required this.emeraldBorder,
    required this.emeraldText,
    required this.amberBg,
    required this.amberBorder,
    required this.amberText,
    required this.violetBg,
    required this.violetBorder,
    required this.violetText,
    required this.dangerBg,
    required this.dangerBorder,
    required this.dangerText,
  });

  factory AppColors.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (!isDark) {
      return const AppColors(
        isDark: false,
        bg: AppPalette.slate50,
        card: Colors.white,
        cardAlt: AppPalette.slate50,
        border: AppPalette.slate200,
        divider: AppPalette.slate100,
        textPrimary: AppPalette.slate900,
        textSecondary: AppPalette.slate600,
        textMuted: AppPalette.slate400,
        inputFill: AppPalette.slate50,
        pillBg: AppPalette.slate100,
        emeraldBg: AppPalette.emerald50,
        emeraldBorder: AppPalette.emerald200,
        emeraldText: AppPalette.emerald700,
        amberBg: AppPalette.amber50,
        amberBorder: AppPalette.amber200,
        amberText: AppPalette.amber700,
        violetBg: AppPalette.violet50,
        violetBorder: AppPalette.violet200,
        violetText: AppPalette.violet700,
        dangerBg: Color(0xFFFFF1F2),
        dangerBorder: Color(0xFFFECDD3),
        dangerText: Color(0xFFBE123C),
      );
    }
    return const AppColors(
      isDark: true,
      bg: Color(0xFF0B1120),
      card: Color(0xFF131C31),
      cardAlt: Color(0xFF1A2540),
      border: Color(0xFF26334D),
      divider: Color(0xFF1E293B),
      textPrimary: Color(0xFFF1F5F9),
      textSecondary: Color(0xFFCBD5E1),
      textMuted: Color(0xFF94A3B8),
      inputFill: Color(0xFF0F172A),
      pillBg: Color(0xFF1E293B),
      emeraldBg: Color(0xFF064E3B),
      emeraldBorder: Color(0xFF047857),
      emeraldText: Color(0xFF6EE7B7),
      amberBg: Color(0xFF451A03),
      amberBorder: Color(0xFFB45309),
      amberText: Color(0xFFFCD34D),
      violetBg: Color(0xFF2E1065),
      violetBorder: Color(0xFF6D28D9),
      violetText: Color(0xFFC4B5FD),
      dangerBg: Color(0xFF4C0519),
      dangerBorder: Color(0xFF9F1239),
      dangerText: Color(0xFFFDA4AF),
    );
  }
}

class UserAvatar extends StatelessWidget {
  final String userId;
  final String name;
  final Uint8List? avatarBytes;
  final double size;
  final double radius;
  final double fontSize;
  final Color? fallbackBg;

  const UserAvatar({
    super.key,
    required this.userId,
    required this.name,
    this.avatarBytes,
    this.size = 42,
    this.radius = 14,
    this.fontSize = 13,
    this.fallbackBg,
  });

  @override
  Widget build(BuildContext context) {
    if (avatarBytes != null && avatarBytes!.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.memory(
          avatarBytes!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: fallbackBg ?? avatarColorFor(userId),
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: Text(
        initialsOf(name),
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: fontSize,
        ),
      ),
    );
  }
}

class CategoryVisual {
  final String id;
  final String label;
  final IconData icon;
  final Color bg;
  final Color fg;
  final Color border;

  const CategoryVisual({
    required this.id,
    required this.label,
    required this.icon,
    required this.bg,
    required this.fg,
    required this.border,
  });
}

const List<CategoryVisual> appCategories = [
  CategoryVisual(
    id: 'Food',
    label: 'Food & Drink',
    icon: Icons.restaurant_rounded,
    bg: Color(0xFFFFFBEB),
    fg: Color(0xFFD97706),
    border: Color(0xFFFDE68A),
  ),
  CategoryVisual(
    id: 'OTT',
    label: 'OTT & Subscriptions',
    icon: Icons.live_tv_rounded,
    bg: Color(0xFFF5F3FF),
    fg: Color(0xFF7C3AED),
    border: Color(0xFFDDD6FE),
  ),
  CategoryVisual(
    id: 'WiFi',
    label: 'WiFi & Internet',
    icon: Icons.wifi_rounded,
    bg: Color(0xFFEFF6FF),
    fg: Color(0xFF2563EB),
    border: Color(0xFFBFDBFE),
  ),
  CategoryVisual(
    id: 'Groceries',
    label: 'Groceries',
    icon: Icons.local_grocery_store_rounded,
    bg: Color(0xFFF7FEE7),
    fg: Color(0xFF65A30D),
    border: Color(0xFFBEF264),
  ),
  CategoryVisual(
    id: 'Fuel',
    label: 'Fuel & Gas',
    icon: Icons.local_gas_station_rounded,
    bg: Color(0xFFFFF7ED),
    fg: Color(0xFFEA580C),
    border: Color(0xFFFED7AA),
  ),
  CategoryVisual(
    id: 'Parking',
    label: 'Parking',
    icon: Icons.local_parking_rounded,
    bg: Color(0xFFEFF6FF),
    fg: Color(0xFF2563EB),
    border: Color(0xFFBFDBFE),
  ),
  CategoryVisual(
    id: 'Toll',
    label: 'Toll & Transit',
    icon: Icons.toll_rounded,
    bg: Color(0xFFECFEFF),
    fg: Color(0xFF0891B2),
    border: Color(0xFFA5F3FC),
  ),
  CategoryVisual(
    id: 'Travel',
    label: 'Travel & Stay',
    icon: Icons.flight_rounded,
    bg: Color(0xFFF0F9FF),
    fg: Color(0xFF0284C7),
    border: Color(0xFFBAE6FD),
  ),
  CategoryVisual(
    id: 'Entertainment',
    label: 'Entertainment',
    icon: Icons.auto_awesome_rounded,
    bg: Color(0xFFFAF5FF),
    fg: Color(0xFF9333EA),
    border: Color(0xFFE9D5FF),
  ),
  CategoryVisual(
    id: 'Home',
    label: 'Utilities & Home',
    icon: Icons.bolt_rounded,
    bg: Color(0xFFECFDF5),
    fg: Color(0xFF059669),
    border: Color(0xFFA7F3D0),
  ),
  CategoryVisual(
    id: 'Shopping',
    label: 'Shopping',
    icon: Icons.shopping_bag_rounded,
    bg: Color(0xFFFFF1F2),
    fg: Color(0xFFE11D48),
    border: Color(0xFFFECDD3),
  ),
  CategoryVisual(
    id: 'Other',
    label: 'Other',
    icon: Icons.receipt_long_rounded,
    bg: Color(0xFFF1F5F9),
    fg: Color(0xFF475569),
    border: Color(0xFFE2E8F0),
  ),
];

CategoryVisual categoryVisualFor(String raw) {
  final lower = raw.toLowerCase();
  if (lower == 'settlement') {
    return const CategoryVisual(
      id: 'settlement',
      label: 'Settlement',
      icon: Icons.credit_card_rounded,
      bg: AppPalette.emerald50,
      fg: AppPalette.emerald600,
      border: AppPalette.emerald200,
    );
  }
  for (final c in appCategories) {
    if (c.id.toLowerCase() == lower) return c;
  }
  if (lower == 'dining' || lower == 'lunch' || lower == 'dinner') return appCategories[0];
  if (lower == 'gas' || lower == 'petrol') return appCategories[2];
  if (lower == 'utilities' || lower == 'rent') return appCategories[7];
  if (lower == 'general') return appCategories[9];
  return appCategories.last;
}

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return 'U';
  if (parts.length == 1) return parts[0].substring(0, parts[0].length >= 2 ? 2 : 1).toUpperCase();
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}

Color avatarColorFor(String key) {
  const palette = [
    Color(0xFF1E293B),
    Color(0xFF059669),
    Color(0xFFD97706),
    Color(0xFF4F46E5),
    Color(0xFFE11D48),
  ];
  final hash = key.codeUnits.fold<int>(0, (a, b) => a + b);
  return palette[hash % palette.length];
}

List<Color> groupGradientFor(String key) {
  const gradients = [
    [Color(0xFF059669), Color(0xFF0F766E)],
    [Color(0xFF1E293B), Color(0xFF0F172A)],
    [Color(0xFFF59E0B), Color(0xFFEA580C)],
    [Color(0xFF4F46E5), Color(0xFF6D28D9)],
  ];
  final hash = key.codeUnits.fold<int>(0, (a, b) => a + b);
  return gradients[hash % gradients.length];
}

String groupEmojiFor(String name, String id) {
  final lower = name.toLowerCase();
  if (lower.contains('trip') || lower.contains('bali') || lower.contains('goa') || lower.contains('travel')) {
    return '🌴';
  }
  if (lower.contains('home') || lower.contains('flat') || lower.contains('apt') || lower.contains('room')) {
    return '🏡';
  }
  if (lower.contains('dinner') || lower.contains('food') || lower.contains('lunch')) {
    return '🍣';
  }
  if (lower.contains('party') || lower.contains('club') || lower.contains('fest')) {
    return '🎡';
  }
  const emojis = ['🌴', '🏡', '🍣', '🎡'];
  final hash = id.codeUnits.fold<int>(0, (a, b) => a + b);
  return emojis[hash % emojis.length];
}

class GroupAvatar extends StatelessWidget {
  final String groupId;
  final String name;
  final bool isCircle;
  final Uint8List? avatarBytes;
  final double size;
  final double radius;
  final double emojiSize;
  final bool translucentFallback;

  const GroupAvatar({
    super.key,
    required this.groupId,
    required this.name,
    this.isCircle = false,
    this.avatarBytes,
    this.size = 44,
    this.radius = 14,
    this.emojiSize = 20,
    this.translucentFallback = false,
  });

  @override
  Widget build(BuildContext context) {
    if (avatarBytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.memory(
          avatarBytes!,
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    }
    final grad = isCircle
        ? const [AppPalette.violet700, AppPalette.indigo600]
        : groupGradientFor(groupId);
    final emoji = isCircle ? '🔄' : groupEmojiFor(name, groupId);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: translucentFallback ? Colors.white.withOpacity(0.2) : null,
        gradient: translucentFallback
            ? null
            : LinearGradient(
                colors: grad,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: Text(emoji, style: TextStyle(fontSize: emojiSize)),
    );
  }
}

String formatRelativeDate(String rawDate, {DateTime? nowOverride}) {
  final trimmed = rawDate.trim();
  if (trimmed.isEmpty) return '';
  final parsed = DateTime.tryParse(trimmed);
  if (parsed == null) return rawDate;
  final now = nowOverride ?? DateTime.now();

  final isDateOnly = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(trimmed);
  if (isDateOnly) {
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(parsed.year, parsed.month, parsed.day);
    final dayDiff = today.difference(target).inDays;
    if (dayDiff <= 0) return 'Today';
    if (dayDiff == 1) return 'Yesterday';
    if (dayDiff < 7) return '${dayDiff}d ago';
    return DateFormat('MMM d').format(target);
  }

  final local = parsed.toLocal();
  final diff = now.difference(local);
  if (diff.isNegative || diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  final today = DateTime(now.year, now.month, now.day);
  final target = DateTime(local.year, local.month, local.day);
  final dayDiff = today.difference(target).inDays;
  if (dayDiff <= 1) return 'Yesterday';
  if (dayDiff < 7) return '${dayDiff}d ago';
  return DateFormat('MMM d').format(local);
}

String formatExpenseRelativeTime(
  String expenseDate,
  String createdAt, {
  DateTime? nowOverride,
}) {
  if (createdAt.trim().isNotEmpty) {
    final createdParsed = DateTime.tryParse(createdAt.trim())?.toLocal();
    if (createdParsed != null) {
      final createdYmd =
          '${createdParsed.year.toString().padLeft(4, '0')}-${createdParsed.month.toString().padLeft(2, '0')}-${createdParsed.day.toString().padLeft(2, '0')}';
      if (expenseDate.trim().isEmpty || expenseDate.trim() == createdYmd) {
        return formatRelativeDate(createdAt, nowOverride: nowOverride);
      }
    }
  }
  return formatRelativeDate(
    expenseDate.isNotEmpty ? expenseDate : createdAt,
    nowOverride: nowOverride,
  );
}

String formatMonthLabel(String rawDate) {
  final parsed = DateTime.tryParse(rawDate);
  if (parsed == null) return 'Recent';
  return DateFormat('MMMM yyyy').format(parsed.toLocal());
}

const List<String> weekdayLabels = [
  '',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const List<String> ordinalLabels = ['', '1st', '2nd', '3rd', '4th'];

String ordinalDaySuffix(int day) {
  if (day >= 11 && day <= 13) return '${day}th';
  switch (day % 10) {
    case 1:
      return '${day}st';
    case 2:
      return '${day}nd';
    case 3:
      return '${day}rd';
    default:
      return '${day}th';
  }
}

String describeRecurringRule(String frequency, String rule) {
  final parts = rule.split(':');
  if (frequency == 'weekly') {
    final wd = int.tryParse(parts.length > 1 ? parts[1] : '1') ?? 1;
    return 'Every ${weekdayLabels[wd.clamp(1, 7)]}';
  }
  if (parts.isNotEmpty && parts[0] == 'monthly_weekday') {
    final ord = int.tryParse(parts.length > 1 ? parts[1] : '1') ?? 1;
    final wd = int.tryParse(parts.length > 2 ? parts[2] : '1') ?? 1;
    return 'Every ${ordinalLabels[ord.clamp(1, 4)]} ${weekdayLabels[wd.clamp(1, 7)]} of month';
  }
  final day = int.tryParse(parts.length > 1 ? parts[1] : '1') ?? 1;
  return 'Every ${ordinalDaySuffix(day.clamp(1, 28))} of month';
}

String computeRecurringPreviewDate(String frequency, String rule) {
  final now = DateTime.now();
  if (frequency == 'weekly') {
    final parts = rule.split(':');
    final targetWd = (int.tryParse(parts.length > 1 ? parts[1] : '1') ?? 1).clamp(1, 7);
    var cand = DateTime(now.year, now.month, now.day).add(const Duration(days: 7));
    while (cand.weekday != targetWd) {
      cand = cand.add(const Duration(days: 1));
    }
    return DateFormat('MMM d').format(cand);
  }
  var nextMonth = now.month + 1;
  var nextYear = now.year;
  if (nextMonth > 12) {
    nextMonth = 1;
    nextYear++;
  }
  final parts = rule.split(':');
  final daysInM = DateTime(nextYear, nextMonth + 1, 0).day;
  DateTime cand;
  if (parts.isNotEmpty && parts[0] == 'monthly_weekday') {
    final ord = (int.tryParse(parts.length > 1 ? parts[1] : '1') ?? 1).clamp(1, 4);
    final wd = (int.tryParse(parts.length > 2 ? parts[2] : '1') ?? 1).clamp(1, 7);
    final firstWd = DateTime(nextYear, nextMonth, 1).weekday;
    var day = 1 + ((wd - firstWd + 7) % 7) + (ord - 1) * 7;
    while (day > daysInM) {
      day -= 7;
    }
    cand = DateTime(nextYear, nextMonth, day);
  } else {
    final day = (int.tryParse(parts.length > 1 ? parts[1] : '5') ?? 5).clamp(1, daysInM);
    cand = DateTime(nextYear, nextMonth, day);
  }
  return DateFormat('MMM d, yyyy').format(cand);
}

String buildUpiQrPayload({
  required String upiId,
  required String name,
  String currency = 'INR',
}) {
  return 'upi://pay?pa=${Uri.encodeComponent(upiId.trim())}&pn=${Uri.encodeComponent(name.trim())}&cu=${Uri.encodeComponent(currency)}';
}

String? formatWhatsAppDigits(String? raw, {String defaultCountryCode = '91'}) {
  final digits = (raw ?? '').replaceAll(RegExp(r'\D'), '');
  if (digits.length < 10 || digits.length > 15) return null;
  if (digits.length == 10) return '$defaultCountryCode$digits';
  return digits;
}

Future<void> showUpiQrDialog({
  required BuildContext context,
  required String upiId,
  required String name,
  String currency = 'INR',
  String? subtitle,
}) async {
  final cleanUpi = upiId.trim();
  if (cleanUpi.isEmpty) return;
  final payload = buildUpiQrPayload(upiId: cleanUpi, name: name, currency: currency);
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        'Scan & Pay $name',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppPalette.slate200),
            ),
            child: QrImageView(
              data: payload,
              version: QrVersions.auto,
              size: 200,
              backgroundColor: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          SelectableText(
            cleanUpi,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle ?? 'Scan with GPay, PhonePe, Paytm, or CRED',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppPalette.slate500),
          ),
        ],
      ),
      actions: [
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: cleanUpi));
            if (ctx.mounted) {
              ScaffoldMessenger.of(ctx).showSnackBar(
                SnackBar(content: Text('Copied UPI ID: $cleanUpi')),
              );
            }
          },
          icon: const Icon(Icons.copy_rounded, size: 16),
          label: const Text('Copy UPI ID'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}
