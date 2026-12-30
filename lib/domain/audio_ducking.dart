enum DuckingStrength {
  light('Light', 6),
  medium('Medium', 12),
  strong('Strong', 18);

  const DuckingStrength(this.label, this.reductionDb);
  final String label;
  final int reductionDb;
}

class AudioDucking {
  const AudioDucking({
    this.enabled = false,
    this.strength = DuckingStrength.medium,
  });

  final bool enabled;
  final DuckingStrength strength;

  AudioDucking copyWith({bool? enabled, DuckingStrength? strength}) =>
      AudioDucking(
        enabled: enabled ?? this.enabled,
        strength: strength ?? this.strength,
      );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'strength': strength.name,
  };

  factory AudioDucking.fromJson(dynamic value) {
    if (value is! Map ||
        value['enabled'] is! bool ||
        !DuckingStrength.values.any((s) => s.name == value['strength'])) {
      throw const FormatException('Invalid voice balance settings.');
    }
    return AudioDucking(
      enabled: value['enabled'] as bool,
      strength: DuckingStrength.values.byName(value['strength'] as String),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AudioDucking &&
      enabled == other.enabled &&
      strength == other.strength;

  @override
  int get hashCode => Object.hash(enabled, strength);
}
