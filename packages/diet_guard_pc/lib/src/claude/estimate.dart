/// The answer that Claude must give, and the check of it.
library;

import 'package:python_compat/python_compat.dart';

const int _maxName = 120;
const double _maxAmount = 5000;
const _macroNames = ['grams', 'kcal', 'protein_g', 'carbs_g', 'fat_g'];
const Map<String, Object?> _numberSchema = {'type': 'number', 'minimum': 0};
const Map<String, Object?> _nameSchema = {
  'type': 'string',
  'minLength': 1,
  'maxLength': _maxName,
};

/// The JSON schema of the answer. `minimum: 0` lets zero grams through, which
/// [Estimate.from] refuses.
final Map<String, Object?> kEstimateSchema = {
  'type': 'object',
  'additionalProperties': false,
  'required': ['desc', ..._macroNames],
  'properties': {
    'desc': _nameSchema,
    for (final name in _macroNames) name: _numberSchema,
    'components': {
      'type': 'array',
      'items': {
        'type': 'object',
        'additionalProperties': false,
        'required': ['name', ..._macroNames],
        'properties': {
          'name': _nameSchema,
          for (final name in _macroNames) name: _numberSchema,
        },
      },
    },
  },
};

/// An answer that breaks the rules.
class InvalidEstimate implements Exception {
  /// Creates it with the rule that was broken.
  const new(this.message);

  /// For the log.
  final String message;
}

/// What one meal weighed and had.
class Estimate {
  /// Creates an estimate; the numbers go by the names of the food log.
  const new(this.desc, this.numbers, {this.components = const []});

  /// Reads the [answer] of the model; throws [InvalidEstimate].
  factory from(Object? answer) {
    if (answer is! Map<String, Object?>) {
      throw const InvalidEstimate('the answer is not an object');
    }
    final numbers = _numbersOf(answer);
    if (numbers['grams']! <= 0) {
      throw const InvalidEstimate('grams must be greater than 0');
    }
    final parts = answer['components'];
    if (parts is! List<Object?>?) {
      throw const InvalidEstimate('components is not a list');
    }
    return Estimate(
      _nameOf(answer, 'desc'),
      numbers,
      components: [for (final part in parts ?? const []) _componentOf(part)],
    );
  }

  /// No food in it at all: for a note that Claude cannot read.
  new nothing(this.desc)
    : numbers = {for (final name in _macroNames) name: 0.0},
      components = const [];

  /// The name of the meal.
  final String desc;

  /// `grams`, `kcal`, `protein_g`, `carbs_g` and `fat_g`, in this order.
  final Map<String, double> numbers;

  /// The parts of the meal, as the food log keeps them.
  final List<Map<String, Object?>> components;

  static Map<String, Object?> _componentOf(Object? part) {
    if (part is! Map<String, Object?>) {
      throw const InvalidEstimate('a component is not an object');
    }
    return {'name': _nameOf(part, 'name'), ..._numbersOf(part)};
  }

  static String _nameOf(Map<String, Object?> data, String key) {
    final value = data[key];
    if (value is! String ||
        value.runes.length > _maxName ||
        pythonStrip(value).isEmpty) {
      throw InvalidEstimate('$key is not a short non-blank string');
    }
    return pythonStrip(value);
  }

  static Map<String, double> _numbersOf(Map<String, Object?> data) => {
    for (final name in _macroNames) name: _numberOf(data, name),
  };

  static double _numberOf(Map<String, Object?> data, String key) {
    final value = data[key];
    if (value is! num) throw InvalidEstimate('$key is not a number');
    final number = value.toDouble();
    // Also refuses what is not a number, as it compares false.
    if (!(number >= 0 && number <= _maxAmount)) {
      throw InvalidEstimate('$key=${pythonStrOf(value)} is out of range');
    }
    return number;
  }
}
