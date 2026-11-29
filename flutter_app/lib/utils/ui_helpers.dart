import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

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

String formatRelativeDate(String rawDate) {
  if (rawDate.isEmpty) return '';
  final parsed = DateTime.tryParse(rawDate);
  if (parsed == null) return rawDate;
  final now = DateTime.now();
  final diff = now.difference(parsed.toLocal());
  if (diff.inHours < 1) return 'Just now';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays == 1) return 'Yesterday';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return DateFormat('MMM d').format(parsed.toLocal());
}

String formatMonthLabel(String rawDate) {
  final parsed = DateTime.tryParse(rawDate);
  if (parsed == null) return 'Recent';
  return DateFormat('MMMM yyyy').format(parsed.toLocal());
}
