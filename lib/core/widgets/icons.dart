import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';

/// Icônes disponibles pour les catégories et collections.
const Map<String, IconData> categoryIcons = {
  'entree': Icons.soup_kitchen_rounded,
  'plat': Icons.dinner_dining_rounded,
  'dessert': Icons.icecream_rounded,
  'breakfast': Icons.free_breakfast_rounded,
  'aperitif': Icons.tapas_rounded,
  'side': Icons.rice_bowl_rounded,
  'sauce': Icons.water_drop_rounded,
  'drink': Icons.local_bar_rounded,
  'pastry': Icons.bakery_dining_rounded,
  'veggie': Icons.eco_rounded,
  'restaurant': Icons.restaurant_rounded,
  'burger': Icons.lunch_dining_rounded,
  'ramen': Icons.ramen_dining_rounded,
  'fish': Icons.set_meal_rounded,
  'egg': Icons.egg_alt_rounded,
  'pizza': Icons.local_pizza_rounded,
  'cookie': Icons.cookie_rounded,
  'grill': Icons.outdoor_grill_rounded,
  'cake': Icons.cake_rounded,
  'tea': Icons.emoji_food_beverage_rounded,
  'kebab': Icons.kebab_dining_rounded,
  'bookmark': Icons.bookmark_rounded,
  'favorite': Icons.favorite_rounded,
  'bolt': Icons.bolt_rounded,
  'sunday': Icons.wb_sunny_rounded,
  'party': Icons.celebration_rounded,
  'test': Icons.science_rounded,
  'savings': Icons.savings_rounded,
  'family': Icons.family_restroom_rounded,
  'star': Icons.star_rounded,
};

IconData iconFor(String key) => categoryIcons[key] ?? Icons.restaurant_rounded;

/// Teintes douces associées aux catégories (fond des tuiles).
const _tints = [
  Color(0xFFE4EDE3), Color(0xFFF3E6D6), Color(0xFFF5E1DA), Color(0xFFE6E8F0),
  Color(0xFFF4EED8), Color(0xFFE2ECEA), Color(0xFFEEE4EF), Color(0xFFE9E4DA),
];
const _tintsDark = [
  Color(0xFF2A3A2D), Color(0xFF3A3128), Color(0xFF3D2C27), Color(0xFF2B2F3A),
  Color(0xFF3A3626), Color(0xFF283836), Color(0xFF362C39), Color(0xFF34302A),
];

Color tintFor(BuildContext context, String seed) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final i = seed.codeUnits.fold<int>(0, (a, b) => a + b) % _tints.length;
  return dark ? _tintsDark[i] : _tints[i];
}

IconData platformIcon(SourcePlatform p) => switch (p) {
      SourcePlatform.instagram => Icons.photo_camera_rounded,
      SourcePlatform.tiktok => Icons.music_note_rounded,
      SourcePlatform.youtube => Icons.smart_display_rounded,
      SourcePlatform.pinterest => Icons.push_pin_rounded,
      SourcePlatform.facebook => Icons.groups_rounded,
      SourcePlatform.website => Icons.language_rounded,
      SourcePlatform.manual => Icons.edit_note_rounded,
    };
