/// Adaptation d'une recette pour le Thermomix TM7 : algorithme local et
/// déterministe.
///
/// Principe : ce qui est écrit dans la recette est repris tel quel ; ce qui
/// manque n'est complété que par un repère publié par Vorwerk, et toujours
/// étiqueté « suggestion » ; le reste est laissé vide et signalé. Aucun
/// ingrédient, aucune quantité et aucune étape ne sont ajoutés.
///
/// Deux familles de sources Vorwerk se complètent :
/// - les repères par aliment et par geste : « Tableaux de ressources » du
///   centre d'aide (2021) et guide « adapter vos recettes » (mars 2023),
///   antérieurs au TM7 ;
/// - ce que le TM7 permet : manuel d'utilisation (avril 2025), centre d'aide
///   (octobre 2025) et pages « TM7, TM6, TM5 » du site (vitesse douce 1 à 2,
///   37 à 120 °C, mode Vapeur à la place du réglage Varoma).
/// Vorwerk déclare les recettes TM5 et TM6 compatibles avec le TM7. En cas de
/// désaccord, la limite du TM7 l'emporte. Non affilié à Vorwerk, non certifié.
library;

import '../core/utils/text.dart';
import 'models.dart';
import 'units.dart';

/// D'où vient un réglage.
enum TmOrigin {
  recipe('recette'),
  suggestion('suggestion'),
  ai('suggestion IA'),
  user('saisi');

  const TmOrigin(this.label);
  final String label;

  /// Valeur à vérifier avant de cuisiner.
  bool get isSuggestion => this == TmOrigin.suggestion || this == TmOrigin.ai;
}

/// Une valeur et sa provenance.
class TmValue<T> {
  const TmValue(this.value, this.origin);
  final T value;
  final TmOrigin origin;
}

/// Durée en secondes, éventuellement une plage.
class TmDuration {
  const TmDuration(this.seconds, [this.maxSeconds]);
  final int seconds;
  final int? maxSeconds;

  @override
  String toString() {
    final max = maxSeconds;
    if (max == null) return _one(seconds);
    if (max < 60) return '$seconds–$max s';
    if (seconds % 60 == 0 && max % 60 == 0 && max < 3600) {
      return '${seconds ~/ 60}–${max ~/ 60} min';
    }
    return '${_one(seconds)}–${_one(max)}';
  }

  static String _one(int s) {
    final h = s ~/ 3600;
    final m = s % 3600 ~/ 60;
    final r = s % 60;
    return [
      if (h > 0) '$h h',
      if (m > 0) '$m min',
      if (r > 0) '$r s',
    ].join(' ');
  }

  /// Lit « 20 min », « 3-4 s », « 1 h 30 ». Nul si le texte n'est pas
  /// exactement une durée.
  static TmDuration? parse(String text) {
    final found = findDurations(text);
    if (found.length != 1) return null;
    final m = _durationPattern.firstMatch(foldText(text))!;
    return m.start == 0 && m.end == foldText(text).trimRight().length
        ? found.single
        : null;
  }
}

/// Température en °C (éventuellement une plage) ou mode Vapeur, qui remplace
/// le réglage Varoma sur le TM7.
class TmHeat {
  const TmHeat(int this.celsius, [this.maxCelsius]) : varoma = false;
  const TmHeat.steam() : celsius = null, maxCelsius = null, varoma = true;
  final int? celsius;
  final int? maxCelsius;
  final bool varoma;

  /// Plage du mode manuel. Seul le mode Rissoler du TM7 atteint 160 °C.
  static const minManual = 37;
  static const maxManual = 120;

  @override
  String toString() => varoma
      ? 'mode Vapeur'
      : '$celsius${maxCelsius == null ? '' : '–$maxCelsius'} °C';

  static TmHeat? parse(String text) {
    final s = foldText(text).trim();
    if (RegExp(r'^(?:mode )?(?:vapeur|varoma)$').hasMatch(s)) {
      return const TmHeat.steam();
    }
    final m = RegExp(
      r'^(\d{2,3})(?:\s*[-–a]\s*(\d{2,3}))?\s*(?:°\s*c?|degres?)?$',
    ).firstMatch(s);
    if (m == null) return null;
    return TmHeat(
      int.parse(m.group(1)!),
      m.group(2) == null ? null : int.parse(m.group(2)!),
    );
  }
}

/// Vitesse (éventuellement une plage) ou fonction particulière.
class TmSpeed {
  const TmSpeed(double this.level, [this.maxLevel]) : function = null;
  const TmSpeed.named(String this.function) : level = null, maxLevel = null;
  final double? level;
  final double? maxLevel;
  final String? function;

  static const kneading = TmSpeed.named('pétrissage');
  static const turbo = TmSpeed.named('Turbo');
  static const stir = TmSpeed.named('mijotage');

  double? get highest => maxLevel ?? level;

  static String _n(double v) => v == v.roundToDouble()
      ? '${v.round()}'
      : v.toString().replaceAll('.', ',');

  /// Valeur seule, telle qu'elle se saisit dans le formulaire.
  String get short =>
      function ?? '${_n(level!)}${maxLevel == null ? '' : '–${_n(maxLevel!)}'}';

  @override
  String toString() => function == null ? 'vitesse $short' : 'mode $function';

  static TmSpeed? parse(String text) {
    final s = foldText(text)
        .replaceFirst(RegExp(r'^\s*(?:vitesse|mode)\s+'), '')
        .trim();
    for (final f in [kneading, turbo, stir]) {
      if (s == foldText(f.function!)) return f;
    }
    final m = RegExp(
      r'^(\d{1,2}(?:[.,]\d)?)(?:\s*[-–a]\s*(\d{1,2}(?:[.,]\d)?))?$',
    ).firstMatch(s);
    if (m == null) return null;
    double n(String v) => double.parse(v.replaceAll(',', '.'));
    return TmSpeed(n(m.group(1)!), m.group(2) == null ? null : n(m.group(2)!));
  }
}

enum TmStatus {
  /// Rien à régler (ajouter, verser, servir…).
  plain('Sans réglage'),
  ready('Prête'),
  toComplete('À compléter'),
  offMachine('Hors Thermomix'),
  notConverted('Non convertie');

  const TmStatus(this.label);
  final String label;
}

/// Étape adaptée, modifiable avant enregistrement.
class ThermomixStep {
  ThermomixStep({
    required this.text,
    this.section,
    this.sourceUncertain = false,
    this.time,
    this.heat,
    this.speed,
    this.reverse,
    this.needsHeat = false,
    this.usesMachine = false,
    this.reason,
    List<String>? hints,
  }) : hints = hints ?? [];

  String text;
  final String? section;

  /// L'étape d'origine était déjà marquée « à vérifier ».
  final bool sourceUncertain;
  TmValue<TmDuration>? time;
  TmValue<TmHeat>? heat;
  TmValue<TmSpeed>? speed;

  /// Présent uniquement si le sens inverse est demandé.
  TmValue<bool>? reverse;

  /// L'étape est une cuisson : la température est attendue.
  bool needsHeat;

  /// L'étape se fait dans le Thermomix.
  bool usesMachine;

  /// Pourquoi l'étape n'est pas convertie.
  String? reason;

  /// Repères et mises en garde.
  final List<String> hints;

  bool get hasSettings =>
      time != null || heat != null || speed != null || reverse != null;

  List<String> get missing => [
    if (time == null) 'durée',
    if (needsHeat && heat == null) 'température',
    if (speed == null) 'vitesse',
  ];

  TmStatus get status {
    if (!usesMachine) {
      if (reason == null) return TmStatus.plain;
      return reason == ambiguousReason
          ? TmStatus.notConverted
          : TmStatus.offMachine;
    }
    return missing.isEmpty ? TmStatus.ready : TmStatus.toComplete;
  }

  static const ambiguousReason = 'action non reconnue';

  /// Réglages impossibles sur le TM7 (en français), vide si tout va bien.
  List<String> get problems {
    if (!usesMachine) return const [];
    final out = <String>[];
    final h = heat?.value;
    if (h != null && !h.varoma) {
      final top = h.maxCelsius ?? h.celsius!;
      if (h.celsius! < TmHeat.minManual || top > TmHeat.maxManual) {
        out.add(
          'Température hors du mode manuel '
          '(${TmHeat.minManual} à ${TmHeat.maxManual} °C).',
        );
      }
    }
    final s = speed?.value;
    if (s?.level != null && (s!.level! < 0.5 || s.highest! > 10)) {
      out.add('Vitesse hors limites (0,5 à 10).');
    }
    if ((h?.varoma ?? false) && (s?.highest ?? 0) > 6) {
      out.add('Cuisson vapeur : vitesse 6 au maximum.');
    }
    if (reverse != null && (s?.highest ?? 0) > 3) {
      out.add('Sens inverse : vitesse 3 au maximum.');
    }
    return out;
  }

  /// Ligne de réglages enregistrée sous le texte de l'étape.
  String? get settingsLine {
    if (!usesMachine) {
      return switch (status) {
        TmStatus.offMachine => 'Hors Thermomix : $reason',
        TmStatus.notConverted => 'Non convertie : $reason',
        _ => null,
      };
    }
    String tag(TmOrigin o) => o.isSuggestion ? ' (${o.label})' : '';
    final t = time, h = heat, r = reverse, s = speed;
    return [
      if (t != null) '${t.value}${tag(t.origin)}',
      if (h != null) '${h.value}${tag(h.origin)}',
      if (r != null) 'sens inverse${tag(r.origin)}',
      if (s != null) '${s.value}${tag(s.origin)}',
      if (missing.isNotEmpty) 'à compléter : ${missing.join(', ')}',
    ].join(' / ');
  }

  RecipeStep toRecipeStep() {
    final line = settingsLine;
    final suggested = [
      time?.origin,
      heat?.origin,
      speed?.origin,
      reverse?.origin,
    ].any((o) => o?.isSuggestion ?? false);
    return RecipeStep(
      text: line == null ? text.trim() : '${text.trim()}\n→ $line',
      section: section,
      uncertain:
          sourceUncertain ||
          status == TmStatus.toComplete ||
          status == TmStatus.notConverted ||
          (usesMachine && suggested),
    );
  }
}

const thermomixTitleSuffix = ' (Thermomix TM7)';
const thermomixTag = 'Thermomix';

bool isThermomixVersion(Recipe r) => r.title.endsWith(thermomixTitleSuffix);

/// Adapte toutes les étapes de [recipe]. L'original n'est pas modifié.
List<ThermomixStep> convertToThermomix(Recipe recipe) => [
  for (final s in recipe.steps) ..._convertStep(s, recipe.ingredients),
];

/// Nouvelle recette, séparée de l'originale.
Recipe buildThermomixRecipe(Recipe original, List<ThermomixStep> steps) {
  final copy = Recipe.fromJson({
    ...original.toJson(),
    'id': newId(),
    'title': '${original.title}$thermomixTitleSuffix',
    'createdAt': null,
    'updatedAt': null,
    'hlc': '',
    'isFavorite': false,
    'rating': null,
    'personalComment': null,
  });
  copy.ingredients = [
    for (final i in original.ingredients)
      Ingredient.fromJson({...i.toJson(), 'id': newId()}),
  ];
  copy.steps = [
    for (final s in steps)
      if (s.text.trim().isNotEmpty) s.toRecipeStep(),
  ];
  final note =
      'Adaptée de « ${original.title} » pour Thermomix TM7. '
      'Réglages à vérifier avant de cuisiner. Adaptation non officielle, '
      'non certifiée par Vorwerk.';
  final notes = original.notes;
  copy.notes = notes == null || notes.isEmpty ? note : '$note\n\n$notes';
  return copy;
}

// ------------------------------------------------------- Lecture des valeurs

const _num = r'(\d{1,3})';
final _durationPattern = RegExp(
  '(?<![\\d/.,])\\b$_num\\s*(?:h|heures?)\\s*(\\d{1,2})?(?:\\s*(?:min|mn|minutes?))?\\b'
  '|(?<![\\d/.,])\\b$_num(?:\\s*(?:a|-|–|ou)\\s*$_num)?\\s*'
  '(heures?|minutes?|min|mn|secondes?|sec|s)\\b',
);

final _half = RegExp(r'^\s*(?:et demie?\b|½|1/2)');
final _quarter = RegExp(r'^\s*(?:et quart\b|¼|1/4)');

/// Toutes les durées écrites en chiffres dans [text].
List<TmDuration> findDurations(String text) {
  final out = <TmDuration>[];
  final f = foldText(text);
  for (final m in _durationPattern.allMatches(f)) {
    final rest = f.substring(m.end);
    final extra = _half.hasMatch(rest)
        ? 1800
        : (_quarter.hasMatch(rest) ? 900 : 0);
    if (m.group(1) != null) {
      out.add(
        TmDuration(
          int.parse(m.group(1)!) * 3600 +
              int.parse(m.group(2) ?? '0') * 60 +
              (m.group(2) == null ? extra : 0),
        ),
      );
      continue;
    }
    final unit = m.group(5)!;
    final k = unit.startsWith('h') ? 3600 : (unit.startsWith('m') ? 60 : 1);
    final a = int.parse(m.group(3)!) * k;
    final b = m.group(4) == null ? null : int.parse(m.group(4)!) * k;
    out.add(TmDuration(a, b != null && b > a ? b : null));
  }
  return out.where((d) => d.seconds > 0).toList();
}

final _tempPattern = RegExp(
  r'\b(\d{2,3})(?:\s*(?:a|-|–)\s*(\d{2,3}))?\s*(?:°\s*c?\b|°|degres?\b)',
);
final _speedPattern = RegExp(
  r'\b(?:vitesse|vit\.?)\s*(\d{1,2}(?:[.,]\d)?)'
  r'(?:\s*(?:a|-|–)\s*(\d{1,2}(?:[.,]\d)?))?',
);

// ---------------------------------------------------------------- Découpage

const _splitVerbs =
    'faire|faites|fais|laisser|laissez|laisse|mixer|mixez|mixe|hacher|hachez|'
    'hache|raper|rapez|cuire|cuisez|mijoter|melanger|melangez|petrir|'
    'petrissez|fouetter|fouettez|battre|battez|enfourner|enfournez|porter|'
    'portez|remuer|remuez|incorporer|incorporez|reserver|reservez|servir|'
    'servez|mettre|mettez|verser|versez|ajouter|ajoutez';
final _connector = RegExp(
  "(?:\\s*,\\s*(?:puis\\s+|et\\s+)?|\\s+(?:puis|et)\\s+)"
  "(?=(?:(?:le|la|les|en|y)\\s+|l['’]\\s*)?(?:$_splitVerbs)\\b)",
);
final _sentenceEnd = RegExp(r'(?<=[^\s.][.!;])\s+(?=[A-ZÀ-ÖØ-Þ])|\n+');

/// Découpe une étape en actions, sans changer les mots.
List<String> splitActions(String text) {
  final out = <String>[];
  for (final sentence in text.split(_sentenceEnd)) {
    // « œ » devient « oe » une fois replié : les positions ne correspondent
    // plus, on ne découpe alors que par phrase.
    final folded = foldText(sentence);
    if (folded.length != sentence.length) {
      out.add(sentence);
      continue;
    }
    var start = 0;
    for (final m in _connector.allMatches(folded)) {
      out.add(sentence.substring(start, m.start));
      start = m.end;
    }
    out.add(sentence.substring(start));
  }
  return [
    for (final s in out)
      if (s.trim().isNotEmpty) capitalize(s.trim()),
  ];
}

String _join(String a, String b) =>
    RegExp(r'[.!;:?]$').hasMatch(a) ? '$a $b' : '$a. $b';

// ------------------------------------------------------------------ Actions

/// Infinitif, « vous » et « nous » partout ; « tu » en tête seulement, car
/// « râpe » et « haché » se confondent une fois les accents retirés.
RegExp _verb(String stems, [String extra = '']) => RegExp(
  '\\b(?:$stems)(?:er|ez|ons)\\b|^(?:$stems)es?\\b'
  '${extra.isEmpty ? '' : '|$extra'}',
);

final _offMachine = <(RegExp, String)>[
  (
    RegExp(r'\bfours?\b|enfourn|prechauff|\bthermostat\b|\bgratin(?:er|ez)\b'),
    'au four',
  ),
  (RegExp(r'\bpoel(?:e|es|er|ez|on)\b|\bplancha\b|\bwok\b'), 'à la poêle'),
  (RegExp(r'\bgrill|barbecue'), 'au gril'),
  (RegExp(r'\bfri(?:re|teuse)\b'), 'friture'),
  (RegExp(r'micro.?ondes?'), 'au micro-ondes'),
  (
    RegExp(r'refrigerat|\bfrigo|congelat|\bau frais\b|\bau froid\b'),
    'au froid',
  ),
  (
    RegExp(
      r'\brepos(?:er|ez|e)?\b|\brefroidir\b|\btiedir\b|\bmariner\b|'
      r'\b(?:laisser|laissez|laisse) (?:lever|pousser|gonfler)\b',
    ),
    'temps d’attente',
  ),
];

final _blend = _verb('mix|moulin', r'\bmixeur\b|\bblender\b');
final _chop = _verb(
  'hach|emin[cç]|cisel|rap|broy|concass|pil',
  r'\bmoudre\b|\bmoulez\b|\ben poudre\b',
);
final _steam = RegExp(r'\bvapeur\b|\bvaroma\b');
final _knead = RegExp(r'\bpetrir\b|\bpetrissez\b|^petris\b');
final _saute = _verb('rissol|dor|saut', r'\brevenir\b');
final _boil = _verb(
  'mijot',
  r'\bbouillir\b|\bebullition\b|\b(?:cuire|cuisez|plong\w+)\b.*\bbouillante?\b',
);
final _gentle = RegExp(
  r'\bfremir\b|\b(?:sans|pas|avant|eviter)\b.{0,20}\b(?:bouillir|ebullition)\b',
);
final _melt = RegExp(r'\bfondre\b|\bbain.marie\b');
final _reduce = RegExp(r'\breduire\b(?! en\b| le feu| la temperature)');
final _cook = _verb(
  'chauff|rechauff',
  r'\bcuire\b|\bcuisez\b|^cuis\b|\b(?:poursuivre|poursuivez|prolonger|prolongez) la cuisson\b|\bsuer\b|\bcompoter\b|\bconfire\b',
);
final _emulsify = _verb('emulsionn', r'\bmonter\b.*\bmayonnaise\b');
final _whip = _verb(
  'fouett',
  r'\bbattre\b|\bbattez\b|^bats\b|\b(?:monter|montez|monte) .*\bneige\b',
);
final _mix = _verb('melang|incorpor|remu', r'\bmelangeons\b');
final _delicate = RegExp(
  r'\bdelicatement\b|\bsans (?:les )?(?:ecraser|casser)',
);

ThermomixStep? _heat(
  TmHeat? suggested, {
  TmSpeed? speed,
  List<String>? hints,
}) => ThermomixStep(
  text: '',
  usesMachine: true,
  needsHeat: true,
  heat: suggested == null ? null : TmValue(suggested, TmOrigin.suggestion),
  speed: speed == null ? null : TmValue(speed, TmOrigin.suggestion),
  hints: hints,
);

/// Remuer doucement : vitesse 1 à 2 (page Vorwerk TM7, TM6, TM5).
const _softStir = TmSpeed(1, 2);

/// « sans mixer », « ne pas remuer » : ce n'est pas l'action demandée.
final _negated = RegExp(
  r'\b(?:sans|ne pas|eviter de)\s+(?:(?:la|le|les|trop|faire|laisser)\s+)*\w+',
);

/// Réglages suggérés pour l'action trouvée dans [f] (texte replié).
ThermomixStep? _suggest(String action, List<Ingredient> ingredients) {
  TmValue<T> s<T>(T v) => TmValue(v, TmOrigin.suggestion);
  if (RegExp(r'\bfremir\b').hasMatch(action)) {
    return _heat(const TmHeat(98), speed: _softStir);
  }
  if (_gentle.hasMatch(action)) {
    return _heat(const TmHeat(80, 95), speed: _softStir);
  }
  final f = action.replaceAll(_negated, ' ');
  if (_steam.hasMatch(f)) {
    return ThermomixStep(
      text: '',
      usesMachine: true,
      needsHeat: true,
      heat: s(const TmHeat.steam()),
      speed: s(const TmSpeed(1)),
      hints: [
        'Repère Vorwerk : 500 g d’eau ou de bouillon dans le bol pour la '
            'vapeur, et 250 g de plus par quart d’heure au-delà de 30 min.',
      ],
    );
  }
  if (_knead.hasMatch(f)) {
    return ThermomixStep(
      text: '',
      usesMachine: true,
      speed: s(TmSpeed.kneading),
      hints: [
        f.contains('brioche')
            ? 'Repère Vorwerk : 5 à 15 min pour une brioche.'
            : 'Repère Vorwerk : 2 à 5 min pour un pain, une pizza ou une pâte '
                  'brisée, 5 à 15 min pour une brioche.',
      ],
    );
  }
  if (_blend.hasMatch(f)) {
    return ThermomixStep(
      text: '',
      usesMachine: true,
      speed: s(const TmSpeed(7, 10)),
      hints: [
        'Si la préparation est chaude, suivez les consignes de sécurité du '
            'mode d’emploi et augmentez la vitesse progressivement.',
      ],
    );
  }
  if (_chop.hasMatch(f)) return _suggestChop(f, ingredients);
  if (_saute.hasMatch(f)) {
    return _heat(
      const TmHeat(120),
      speed: const TmSpeed(1),
      hints: [
        'Repère Vorwerk : 3 à 4 min avec une matière grasse. Pour colorer '
            'davantage, le mode Rissoler du TM7 monte à 160 °C.',
      ],
    );
  }
  if (_boil.hasMatch(f)) {
    return _heat(const TmHeat(100), speed: _softStir);
  }
  if (_melt.hasMatch(f)) return _suggestMelt(f);
  if (_reduce.hasMatch(f)) return _heat(const TmHeat(105, 115));
  if (_cook.hasMatch(f)) return _heat(null);
  if (_emulsify.hasMatch(f)) {
    return ThermomixStep(
      text: '',
      usesMachine: true,
      speed: s(const TmSpeed(4, 6)),
    );
  }
  if (_whip.hasMatch(f)) {
    return ThermomixStep(
      text: '',
      usesMachine: true,
      speed: RegExp(r'\bneige\b|\bblancs?\b').hasMatch(f)
          ? s(const TmSpeed(3.5))
          : (RegExp(r'\bcreme\b').hasMatch(f) ? s(const TmSpeed(3)) : null),
      hints: [
        'Avec le fouet papillon : vitesse 4 au maximum. Surveillez, la durée '
            'dépend de la quantité.',
      ],
    );
  }
  if (_mix.hasMatch(f)) {
    return ThermomixStep(
      text: '',
      usesMachine: true,
      speed: s(_softStir),
      reverse: _delicate.hasMatch(f) ? s(true) : null,
    );
  }
  return null;
}

ThermomixStep? _suggestMelt(String f) {
  final chocolate = f.contains('chocolat');
  final butter = RegExp(r'\bbeurre\b').hasMatch(f);
  if (chocolate && butter) return _heat(const TmHeat(50, 55));
  if (chocolate) {
    final white = f.contains('chocolat blanc');
    return _heat(
      TmHeat(white ? 45 : 50),
      speed: const TmSpeed(1),
      hints: ['Repère Vorwerk : ${white ? 4 : 5} min, selon la quantité.'],
    );
  }
  if (butter) {
    return _heat(
      const TmHeat(55),
      speed: const TmSpeed(2),
      hints: ['Repère Vorwerk : 3 min en morceaux, selon la quantité.'],
    );
  }
  return _heat(const TmHeat(37, 55));
}

// ----------------------------------------------------- Hacher, râper, moudre

/// Repère de hachage pour une plage de poids (en grammes).
class _Cut {
  const _Cut(this.minG, this.maxG, this.sec, [this.maxSec]);
  final int minG;
  final int maxG;
  final int sec;
  final int? maxSec;
}

class _Food {
  const _Food(this.pattern, this.speed, this.cuts, {this.fine});
  final String pattern;
  final double speed;
  final List<_Cut> cuts;

  /// Repère différent quand la recette demande un résultat fin.
  final _Food? fine;
}

const _herbs = _Food(
  r'persil|basilic|coriandre|ciboulette|menthe|aneth|herbes',
  6,
  [_Cut(5, 5, 3, 4), _Cut(10, 25, 4, 6), _Cut(30, 40, 5, 9)],
);

const _foods = <_Food>[
  _Food(r'oignons?', 5, [
    _Cut(30, 70, 3, 4),
    _Cut(100, 200, 4),
    _Cut(220, 350, 4, 5),
    _Cut(400, 500, 5, 6),
  ]),
  _herbs,
  _Food(r'carottes?', 5, [
    _Cut(100, 180, 3, 4),
    _Cut(200, 450, 4, 6),
    _Cut(500, 700, 5, 7),
  ]),
  _Food(r'pommes? de terre', 5, [_Cut(200, 500, 4, 7), _Cut(600, 800, 5, 10)]),
  _Food(r'chou(?: blanc| rouge)?(?! fleur|-fleur)', 5, [
    _Cut(200, 400, 2, 4),
  ], fine: _Food('', 5, [_Cut(200, 400, 6, 8)])),
  _Food(r'pommes?(?! de terre)', 4.5, [
    _Cut(100, 300, 2, 3),
    _Cut(350, 600, 3, 4),
  ]),
  _Food(r'chocolat noir', 7, [
    _Cut(70, 200, 3, 4),
    _Cut(250, 300, 4, 5),
  ], fine: _Food('', 8, [_Cut(70, 200, 10, 12), _Cut(250, 300, 12, 15)])),
  _Food(r'parmesan', 10, [_Cut(50, 70, 10), _Cut(100, 250, 12, 20)]),
  _Food(r'gruyere|emmental', 7, [_Cut(70, 300, 5, 14)]),
  _Food(r'amandes?|noisettes?', 6, [
    _Cut(100, 100, 3, 5),
    _Cut(200, 300, 4, 6),
  ], fine: _Food('', 7, [_Cut(100, 200, 6, 10)])),
];

ThermomixStep _suggestChop(String f, List<Ingredient> ingredients) {
  TmValue<T> s<T>(T v) => TmValue(v, TmOrigin.suggestion);
  final step = ThermomixStep(text: '', usesMachine: true);
  if (RegExp(r'\bemin').hasMatch(f)) {
    step.hints.add('Le couteau hache plus qu’il n’émince.');
  }

  final garlic = RegExp(r'\bail\b').hasMatch(f);
  final foods = [
    for (final food in _foods)
      if (RegExp('\\b(?:${food.pattern})\\b').hasMatch(f)) food,
  ];
  if (garlic && foods.isEmpty) {
    final i = _ingredientMatching(r'ail', ingredients);
    if (i?.unit == 'gousse' && i?.quantity == 1 && i?.quantityMax == null) {
      step.time = s(const TmDuration(2));
      step.speed = s(const TmSpeed(8));
    } else {
      step.hints.add('Repère Vorwerk : 1 gousse d’ail, 2 s à vitesse 8.');
    }
    return step;
  }
  if (foods.length != 1 || garlic) {
    if (foods.length > 1 || (garlic && foods.isNotEmpty)) {
      step.hints.add(
        'Plusieurs aliments à hacher : les réglages diffèrent, '
        'hachez-les séparément.',
      );
    }
    return step;
  }

  final food = foods.single;
  final fine = RegExp(r'\bfin(?:ement)?\b|\ben poudre\b').hasMatch(f);
  final rule = fine && food.fine != null ? food.fine! : food;
  step.speed = s(TmSpeed(rule.speed));
  // Le poids de la liste ne vaut que si tout l'ingrédient est haché ici.
  final partial = RegExp(
    r'\bmoitie\b|\btiers\b|\breste\b|\bquelques\b|\bpeu\b|\d\s*k?g\b',
  ).hasMatch(f);
  final grams = partial
      ? null
      : _grams(_ingredientMatching(food.pattern, ingredients));
  final cut = grams == null
      ? null
      : rule.cuts.where((c) => grams >= c.minG && grams <= c.maxG).firstOrNull;
  if (grams == null &&
      !partial &&
      food == _herbs &&
      !f.contains('ciboulette')) {
    step.time = s(const TmDuration(3));
    step.speed = s(const TmSpeed(7));
    step.hints.add('Herbes et bol bien secs.');
  } else if (cut != null) {
    step.time = s(TmDuration(cut.sec, cut.maxSec));
  } else {
    final refs = [
      for (final c in rule.cuts)
        '${c.minG == c.maxG ? '${c.minG}' : '${c.minG} à ${c.maxG}'} g : '
            '${TmDuration(c.sec, c.maxSec)}',
    ];
    step.hints.add(
      'Durée selon le poids. Repères Vorwerk : ${refs.join(' ; ')}.',
    );
  }
  return step;
}

Ingredient? _ingredientMatching(String pattern, List<Ingredient> all) {
  final re = RegExp('\\b(?:$pattern)\\b');
  final found = all.where((i) => re.hasMatch(foldText(i.name))).toList();
  // Deux lignes (« 200 g de carottes » pour la soupe et 50 g pour le
  // décor) : impossible de savoir laquelle est visée.
  return found.length == 1 ? found.single : null;
}

double? _grams(Ingredient? i) {
  if (i?.quantity == null || i!.quantityMax != null || i.unit == null) {
    return null;
  }
  return convert(i.quantity!, i.unit!, 'g');
}

// --------------------------------------------------------------- Conversion

/// Analyse une action isolée.
ThermomixStep _convertAction(String text, List<Ingredient> ingredients) {
  final f = foldText(text);
  for (final (pattern, reason) in _offMachine) {
    if (pattern.hasMatch(f)) return ThermomixStep(text: text, reason: reason);
  }

  final durations = findDurations(text);
  final temps = _tempPattern.allMatches(f).toList();
  final speeds = _speedPattern.allMatches(f).toList();
  final reverse = RegExp(r'\bsens inverse\b').hasMatch(f);
  final turbo = RegExp(r'\bturbo\b').hasMatch(f);
  final explicitMachine = speeds.isNotEmpty || reverse || turbo;

  var step = _suggest(f, ingredients);
  if (step == null) {
    if (explicitMachine) {
      step = ThermomixStep(text: text, usesMachine: true);
    } else if (durations.isNotEmpty || temps.isNotEmpty) {
      return ThermomixStep(text: text, reason: ThermomixStep.ambiguousReason);
    } else {
      return ThermomixStep(text: text);
    }
  }
  step.text = text;

  if (durations.length == 1) {
    step.time = TmValue(durations.single, TmOrigin.recipe);
  } else if (durations.length > 1) {
    step.time = null;
    step.hints.add('Plusieurs durées dans cette étape : choisissez.');
  }

  if (temps.length == 1) {
    final m = temps.single;
    final a = int.parse(m.group(1)!);
    final b = m.group(2) == null ? null : int.parse(m.group(2)!);
    if ((b ?? a) > TmHeat.maxManual) {
      return ThermomixStep(
        text: text,
        reason:
            '${b ?? a} °C dépasse le mode manuel (${TmHeat.maxManual} °C) ; '
            'le mode Rissoler du TM7 monte à 160 °C',
      );
    }
    if (a < TmHeat.minManual) {
      step.heat = null;
      step.hints.add('$a °C est sous le minimum réglable.');
    } else {
      step.heat = TmValue(TmHeat(a, b), TmOrigin.recipe);
    }
  } else if (temps.length > 1) {
    step.heat = null;
    step.needsHeat = true;
    step.hints.add('Plusieurs températures dans cette étape : choisissez.');
  }

  if (turbo) {
    step.speed = const TmValue(TmSpeed.turbo, TmOrigin.recipe);
    step.hints.add('Turbo indisponible si le bol dépasse 60 °C.');
  } else if (speeds.length == 1) {
    double n(String v) => double.parse(v.replaceAll(',', '.'));
    final m = speeds.single;
    step.speed = TmValue(
      TmSpeed(n(m.group(1)!), m.group(2) == null ? null : n(m.group(2)!)),
      TmOrigin.recipe,
    );
  } else if (speeds.length > 1) {
    step.speed = null;
    step.hints.add('Plusieurs vitesses dans cette étape : choisissez.');
  }
  if (reverse) step.reverse = const TmValue(true, TmOrigin.recipe);
  return step;
}

List<ThermomixStep> _convertStep(RecipeStep source, List<Ingredient> ings) {
  final out = <ThermomixStep>[];
  String? pending; // actions sans réglage, jointes à la suivante
  ThermomixStep finish(ThermomixStep s, String text) => ThermomixStep(
    text: text,
    section: source.section,
    sourceUncertain: source.uncertain,
    time: s.time,
    heat: s.heat,
    speed: s.speed,
    reverse: s.reverse,
    needsHeat: s.needsHeat,
    usesMachine: s.usesMachine,
    reason: s.reason,
    hints: s.hints,
  );
  for (final action in splitActions(source.text)) {
    final s = _convertAction(action, ings);
    final text = pending == null ? action : _join(pending, action);
    if (s.status == TmStatus.plain) {
      pending = text;
      continue;
    }
    out.add(finish(s, text));
    pending = null;
  }
  if (pending != null) out.add(finish(ThermomixStep(text: pending), pending));
  return out;
}
