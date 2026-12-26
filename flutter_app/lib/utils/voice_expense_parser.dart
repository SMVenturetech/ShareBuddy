import 'dart:math';
import '../models/models.dart';

class VoiceExpenseDraft {
  final int? amountCents;
  final String description;
  final String category;
  final String? paidByUserId;
  final String splitType; // 'equal' | 'exact' | 'percent'
  final List<String> includedUserIds;
  final String rawTranscript;

  const VoiceExpenseDraft({
    required this.amountCents,
    required this.description,
    required this.category,
    required this.paidByUserId,
    required this.splitType,
    required this.includedUserIds,
    required this.rawTranscript,
  });

  bool get isValidAmount => amountCents != null && amountCents! > 0;
}

const Map<String, List<String>> _kCategoryKeywords = {
  'Food': [
    'tea',
    'chai',
    'coffee',
    'lunch',
    'dinner',
    'breakfast',
    'snack',
    'snacks',
    'biryani',
    'food',
    'meal',
    'meals',
    'pizza',
    'burger',
    'restaurant',
    'hotel food',
    'juice',
    'drinks',
  ],
  'Transport': [
    'uber',
    'ola',
    'rapido',
    'auto',
    'cab',
    'taxi',
    'bus',
    'train',
    'metro',
    'flight',
    'fuel',
    'petrol',
    'diesel',
    'toll',
    'parking',
    'travel',
  ],
  'Stay': ['hotel', 'room', 'stay', 'resort', 'airbnb', 'lodge', 'hostel', 'homestay'],
  'Shopping': ['shopping', 'grocery', 'groceries', 'market', 'water', 'bottle', 'bag', 'gift'],
  'Tickets': ['ticket', 'tickets', 'entry', 'museum', 'park', 'movie', 'show', 'boating'],
  'OTT': ['netflix', 'prime', 'hotstar', 'spotify', 'youtube', 'zee5', 'sonyliv', 'ott', 'subscription'],
  'Wifi/Utilities': ['wifi', 'internet', 'broadband', 'electricity', 'current', 'water bill', 'gas', 'rent', 'bill'],
};

VoiceExpenseDraft parseVoiceExpense({
  required String transcript,
  required List<AppUser> members,
  required String currentUserId,
  required String defaultCategory,
}) {
  final raw = transcript.trim();
  final lower = raw.toLowerCase();

  // 1. Extract amount (supports "100", "rs 100", "₹250.50", "1,250", "100 rupees/bucks")
  int? amountCents;
  final amountMatches = RegExp(
    r'(?:rs\.?|inr|₹)?\s*(\d{1,3}(?:,\d{3})+|\d+(?:\.\d{1,2})?)\s*(?:rs\.?|rupees?|bucks?|inr)?',
    caseSensitive: false,
  ).allMatches(raw);

  for (final m in amountMatches) {
    final full = (m.group(0) ?? '').toLowerCase();
    final numStr = (m.group(1) ?? '').replaceAll(',', '');
    final parsed = double.tryParse(numStr);
    if (parsed != null && parsed > 0) {
      // Avoid picking tiny percentages like "50%" as amount if followed by %
      final end = m.end;
      if (end < raw.length && raw[end] == '%') continue;
      // Prefer matches that either look like money or take the first positive number
      if (full.contains('rs') ||
          full.contains('rupee') ||
          full.contains('buck') ||
          full.contains('₹') ||
          amountCents == null) {
        amountCents = (parsed * 100).round();
        if (full.contains('rs') || full.contains('rupee') || full.contains('₹')) {
          break;
        }
      }
    }
  }

  // 2. Detect split type
  var splitType = 'equal';
  if (RegExp(r'\b(percent|percentage|%)\b', caseSensitive: false).hasMatch(lower)) {
    splitType = 'percent';
  } else if (RegExp(r'\b(exact|custom|unequal)\b', caseSensitive: false).hasMatch(lower)) {
    splitType = 'exact';
  }

  // 3. Detect category
  var category = defaultCategory;
  for (final entry in _kCategoryKeywords.entries) {
    for (final kw in entry.value) {
      if (RegExp('\\b${RegExp.escape(kw)}\\b', caseSensitive: false).hasMatch(lower)) {
        category = entry.key;
        break;
      }
    }
    if (category != defaultCategory) break;
  }

  // 4. Detect payer ("paid by <name>" or "<name> paid")
  String? paidBy = currentUserId;
  for (final m in members) {
    final first = m.shortName.toLowerCase();
    if (first.length < 2) continue;
    final fullLower = m.name.trim().toLowerCase();
    if (RegExp('\\b(?:paid\\s+by|by)\\s+(?:${RegExp.escape(fullLower)}|${RegExp.escape(first)})\\b',
            caseSensitive: false)
        .hasMatch(lower) ||
        RegExp('\\b(?:${RegExp.escape(fullLower)}|${RegExp.escape(first)})\\s+paid\\b',
            caseSensitive: false)
        .hasMatch(lower)) {
      paidBy = m.id;
      break;
    }
  }

  // 5. Detect included participants if explicitly named (e.g. "split between Sanoj and Lijo", "except Rahul")
  List<String> includedIds = members.map((m) => m.id).toList();
  final exceptMatch = RegExp(r'\b(?:except|without|exclude|excluding)\s+(.+)$', caseSensitive: false)
      .firstMatch(lower);
  if (exceptMatch != null) {
    final excludedChunk = exceptMatch.group(1) ?? '';
    final excluded = <String>{};
    for (final m in members) {
      final first = m.shortName.toLowerCase();
      if (first.length >= 2 &&
          RegExp('\\b(?:${RegExp.escape(m.name.toLowerCase())}|${RegExp.escape(first)})\\b')
              .hasMatch(excludedChunk)) {
        excluded.add(m.id);
      }
    }
    final remaining = members.where((m) => !excluded.contains(m.id)).map((m) => m.id).toList();
    if (remaining.isNotEmpty) {
      includedIds = remaining;
    }
  } else {
    final betweenMatch = RegExp(
      r'\b(?:between|with|for)\s+([a-z0-9\s,&]+)$',
      caseSensitive: false,
    ).firstMatch(lower);
    if (betweenMatch != null) {
      final chunk = betweenMatch.group(1) ?? '';
      final matched = <String>[];
      for (final m in members) {
        final first = m.shortName.toLowerCase();
        if (first.length >= 2 &&
            RegExp('\\b(?:${RegExp.escape(m.name.toLowerCase())}|${RegExp.escape(first)})\\b')
                .hasMatch(chunk)) {
          matched.add(m.id);
        }
      }
      if (matched.isNotEmpty) {
        // Always ensure at least 1 participant; include payer too if "with X" was used
        if (lower.contains(' with ') && paidBy != null && !matched.contains(paidBy)) {
          matched.insert(0, paidBy);
        }
        includedIds = matched;
      }
    }
  }

  // 6. Clean description
  var desc = raw;
  desc = desc.replaceAll(
    RegExp(r'(?:rs\.?|inr|₹)\s*\d+(?:,\d{3})*(?:\.\d{1,2})?', caseSensitive: false),
    ' ',
  );
  desc = desc.replaceAll(
    RegExp(r'\b\d+(?:,\d{3})*(?:\.\d{1,2})?\s*(?:rs\.?|rupees?|bucks?|inr)\b', caseSensitive: false),
    ' ',
  );
  desc = desc.replaceAll(
    RegExp(
      r'\b(paid by|split|equally|equal|even|evenly|between|among|percentage|percent|exact)\b',
      caseSensitive: false,
    ),
    ' ',
  );
  // Remove leading standalone amount if still present
  desc = desc.replaceFirst(RegExp(r'^\s*\d+(?:\.\d{1,2})?\s*'), ' ');
  desc = desc.replaceAll(RegExp(r'\b(?:i\s+paid|paid|for|spent|on|rupees?|rs)\b', caseSensitive: false), ' ');
  desc = desc.replaceAll(RegExp(r'\s+'), ' ').trim();
  desc = desc.replaceAll(RegExp(r'^[,.\-:]+|[,.\-:]+$'), '').trim();

  if (desc.isEmpty) {
    desc = category;
  } else {
    desc = desc[0].toUpperCase() + desc.substring(1);
    if (desc.length > 60) {
      desc = desc.substring(0, min(60, desc.length)).trim();
    }
  }

  return VoiceExpenseDraft(
    amountCents: amountCents,
    description: desc,
    category: category,
    paidByUserId: paidBy,
    splitType: splitType,
    includedUserIds: includedIds,
    rawTranscript: raw,
  );
}
