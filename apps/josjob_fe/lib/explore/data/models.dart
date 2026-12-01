part of '../explore_page.dart';

// =========================================================================
// Domain model — the course as the backend catalog actually stores it, plus
// the (single) sort control. Industry is a free-form name string from the
// backend master data, not a fixed enum; its visual language is resolved by
// name in data.dart.
// =========================================================================

enum _SortBy { az, za, mostClasses }

extension on _SortBy {
  String get label => switch (this) {
    _SortBy.az => 'Name (A–Z)',
    _SortBy.za => 'Name (Z–A)',
    _SortBy.mostClasses => 'Most classes',
  };
}

/// Per-industry visual language. Thumbnails are gradient blocks (no images):
/// a light [tint] diagonally into a saturated [gradEnd], with [icon] as both a
/// solid-chip glyph and a faint watermark. Resolved from an industry NAME.
class _IndustryVisual {
  final String short;
  final IconData icon;
  final Color tint;
  final Color iconColor;
  final Color gradEnd;
  const _IndustryVisual(
    this.short,
    this.icon,
    this.tint,
    this.iconColor,
    this.gradEnd,
  );
}

/// A catalog course, backed 1:1 by [CourseSummary] from the backend. Only the
/// fields the backend stores — no fabricated level/rating/duration.
class _Course {
  final bool hasCurriculum;
  final List<String> skillTags;
  final String id;
  final String title;
  final String summary; // = description
  final List<String> industries; // industry names
  final String? section; // section (category) name
  final int classCount;
  final int? priceCents; // null/0 = no USD price (Stripe)
  final int? priceCentsIdr; // null/0 = no IDR price (Midtrans)
  final String currency;

  const _Course({
    this.hasCurriculum = false,
    this.skillTags = const [],
    required this.id,
    required this.title,
    required this.summary,
    required this.industries,
    required this.section,
    required this.classCount,
    required this.currency,
    this.priceCents,
    this.priceCentsIdr,
  });

  factory _Course.fromApi(CourseSummary c) => _Course(
    hasCurriculum: c.hasCurriculum,
    skillTags: c.skillTags,
    id: c.id,
    title: c.title,
    summary: c.description,
    industries: c.industries,
    section: c.sectionName,
    classCount: c.classCount,
    priceCents: c.priceCents,
    priceCentsIdr: c.priceCentsIdr,
    currency: c.currency,
  );

  /// The industry that drives the card's visual language (first listed).
  String? get primaryIndustry =>
      industries.isNotEmpty ? industries.first : null;

  bool get isFree =>
      (priceCents == null || priceCents! <= 0) &&
      (priceCentsIdr == null || priceCentsIdr! <= 0);

  /// e.g. "$49.00", or null when free. Prefers the USD price.
  String? get priceLabel {
    if (isFree) return null;
    if (priceCents != null && priceCents! > 0) return formatPrice(priceCents!, currency);
    return priceLabelIdr;
  }

  /// e.g. "IDR 799,000", or null when there is no IDR price.
  String? get priceLabelIdr =>
      (priceCentsIdr == null || priceCentsIdr! <= 0)
          ? null
          : formatPriceIdr(priceCentsIdr!);
}
