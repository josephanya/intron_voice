/// Documented language and voice catalog helpers for Intron Voice APIs.
///
/// The authoritative lists live in the public documentation:
/// https://docs.voice.intron.io/docs/stt/supported-languages and
/// https://docs.voice.intron.io/docs/tts/supported-languages-and-accents.
/// These constants are intentionally small value objects so callers can still
/// pass raw documented string values when the service catalog changes.
final class IntronLanguage {
  /// Creates a language catalog entry.
  const IntronLanguage({
    required this.code,
    required this.displayName,
    this.supportsStt = true,
    this.supportsTts = false,
    this.isCodeSwitched = false,
  });

  /// Server language code.
  final String code;

  /// Human-readable language name from the documentation.
  final String displayName;

  /// Whether the language appears in the documented STT language table.
  final bool supportsStt;

  /// Whether the language appears in the documented TTS language/accent table.
  final bool supportsTts;

  /// Whether the STT table marks this language as code-switched.
  final bool isCodeSwitched;

  /// Afrikaans / Afrikaans-English.
  static const afrikaans = IntronLanguage(
    code: 'af',
    displayName: 'Afrikaans',
    supportsTts: true,
    isCodeSwitched: true,
  );

  /// Akan-English.
  static const akan = IntronLanguage(
    code: 'ak',
    displayName: 'Akan-English',
    isCodeSwitched: true,
  );

  /// Amharic / Amharic-English.
  static const amharic = IntronLanguage(
    code: 'am',
    displayName: 'Amharic',
    supportsTts: true,
    isCodeSwitched: true,
  );

  /// Arabic.
  static const arabic = IntronLanguage(code: 'ar', displayName: 'Arabic');

  /// Bemba.
  static const bemba = IntronLanguage(code: 'bem', displayName: 'Bemba');

  /// Bulgarian.
  static const bulgarian = IntronLanguage(code: 'bg', displayName: 'Bulgarian');

  /// Czech.
  static const czech = IntronLanguage(code: 'cs', displayName: 'Czech');

  /// Danish.
  static const danish = IntronLanguage(code: 'da', displayName: 'Danish');

  /// German.
  static const german = IntronLanguage(code: 'de', displayName: 'German');

  /// Greek.
  static const greek = IntronLanguage(code: 'el', displayName: 'Greek');

  /// English.
  static const english = IntronLanguage(
    code: 'en',
    displayName: 'English',
    supportsTts: true,
  );

  /// Spanish.
  static const spanish = IntronLanguage(code: 'es', displayName: 'Spanish');

  /// Estonian.
  static const estonian = IntronLanguage(code: 'et', displayName: 'Estonian');

  /// Finnish.
  static const finnish = IntronLanguage(code: 'fi', displayName: 'Finnish');

  /// French.
  static const french = IntronLanguage(code: 'fr', displayName: 'French');

  /// Fulani.
  static const fulani = IntronLanguage(code: 'ff', displayName: 'Fulani');

  /// Fulani (Pulaar).
  static const fulaniPulaar = IntronLanguage(
    code: 'fuc',
    displayName: 'Fulani (Pulaar)',
  );

  /// Fulani (Pular).
  static const fulaniPular = IntronLanguage(
    code: 'fuf',
    displayName: 'Fulani (Pular)',
  );

  /// Fulani (Adamawa Fulfulde).
  static const fulaniAdamawa = IntronLanguage(
    code: 'fub',
    displayName: 'Fulani (Adamawa Fulfulde)',
  );

  /// Fulani (Nigerian Fulfulde).
  static const fulaniNigerian = IntronLanguage(
    code: 'fuv',
    displayName: 'Fulani (Nigerian Fulfulde)',
  );

  /// Fulani (Central-Eastern Niger Fulfulde).
  static const fulaniCentralEasternNiger = IntronLanguage(
    code: 'fuq',
    displayName: 'Fulani (Central-Eastern Niger Fulfulde)',
  );

  /// Fulani (Borgu Fulfulde).
  static const fulaniBorgu = IntronLanguage(
    code: 'fue',
    displayName: 'Fulani (Borgu Fulfulde)',
  );

  /// Fulani (Maasina Fulfulde).
  static const fulaniMaasina = IntronLanguage(
    code: 'ffm',
    displayName: 'Fulani (Maasina Fulfulde)',
  );

  /// Ga.
  static const ga = IntronLanguage(code: 'gaa', displayName: 'Ga');

  /// Hausa / Hausa-English.
  static const hausa = IntronLanguage(
    code: 'ha',
    displayName: 'Hausa',
    supportsTts: true,
    isCodeSwitched: true,
  );

  /// Croatian.
  static const croatian = IntronLanguage(code: 'hr', displayName: 'Croatian');

  /// Hungarian.
  static const hungarian = IntronLanguage(code: 'hu', displayName: 'Hungarian');

  /// Igbo / Igbo-English.
  static const igbo = IntronLanguage(
    code: 'ig',
    displayName: 'Igbo',
    supportsTts: true,
    isCodeSwitched: true,
  );

  /// Italian.
  static const italian = IntronLanguage(code: 'it', displayName: 'Italian');

  /// Lithuanian.
  static const lithuanian =
      IntronLanguage(code: 'lt', displayName: 'Lithuanian');

  /// Latvian.
  static const latvian = IntronLanguage(code: 'lv', displayName: 'Latvian');

  /// Luganda / Luganda-English.
  static const luganda = IntronLanguage(
    code: 'lg',
    displayName: 'Luganda',
    supportsTts: true,
    isCodeSwitched: true,
  );

  /// Maltese.
  static const maltese = IntronLanguage(code: 'mt', displayName: 'Maltese');

  /// Dutch.
  static const dutch = IntronLanguage(code: 'nl', displayName: 'Dutch');

  /// Northern Sotho.
  static const northernSotho = IntronLanguage(
    code: 'nso',
    displayName: 'Northern Sotho',
  );

  /// Nyankole.
  static const nyankole = IntronLanguage(code: 'nyn', displayName: 'Nyankole');

  /// Oromo.
  static const oromo = IntronLanguage(
    code: 'om',
    displayName: 'Oromo',
    supportsTts: true,
  );

  /// Pidgin / Pidgin-English.
  static const pidgin = IntronLanguage(
    code: 'pcm',
    displayName: 'Pidgin',
    supportsTts: true,
    isCodeSwitched: true,
  );

  /// Polish.
  static const polish = IntronLanguage(code: 'pl', displayName: 'Polish');

  /// Portuguese.
  static const portuguese =
      IntronLanguage(code: 'pt', displayName: 'Portuguese');

  /// Romanian.
  static const romanian = IntronLanguage(code: 'ro', displayName: 'Romanian');

  /// Russian.
  static const russian = IntronLanguage(code: 'ru', displayName: 'Russian');

  /// Kinyarwanda / Kinyarwanda-English-French.
  static const kinyarwanda = IntronLanguage(
    code: 'rw',
    displayName: 'Kinyarwanda',
    supportsTts: true,
    isCodeSwitched: true,
  );

  /// Slovak.
  static const slovak = IntronLanguage(code: 'sk', displayName: 'Slovak');

  /// Slovenian.
  static const slovenian = IntronLanguage(code: 'sl', displayName: 'Slovenian');

  /// Shona.
  static const shona = IntronLanguage(
    code: 'sn',
    displayName: 'Shona',
    supportsTts: true,
  );

  /// Sotho.
  static const sotho = IntronLanguage(code: 'st', displayName: 'Sotho');

  /// Swedish.
  static const swedish = IntronLanguage(code: 'sv', displayName: 'Swedish');

  /// Swahili / Swahili-English.
  static const swahili = IntronLanguage(
    code: 'sw',
    displayName: 'Swahili',
    supportsTts: true,
    isCodeSwitched: true,
  );

  /// Tswana.
  static const tswana = IntronLanguage(code: 'tn', displayName: 'Tswana');

  /// Twi.
  static const twi = IntronLanguage(code: 'tw', displayName: 'Twi');

  /// Ukrainian.
  static const ukrainian = IntronLanguage(code: 'uk', displayName: 'Ukrainian');

  /// Wolof / Wolof-English.
  static const wolof = IntronLanguage(
    code: 'wo',
    displayName: 'Wolof',
    supportsTts: true,
    isCodeSwitched: true,
  );

  /// Xhosa.
  static const xhosa = IntronLanguage(code: 'xh', displayName: 'Xhosa');

  /// Yoruba / Yoruba-English.
  static const yoruba = IntronLanguage(
    code: 'yo',
    displayName: 'Yoruba',
    supportsTts: true,
    isCodeSwitched: true,
  );

  /// Zulu-English.
  static const zulu = IntronLanguage(
    code: 'zu',
    displayName: 'Zulu-English',
    isCodeSwitched: true,
  );

  /// Dholuo (Luo).
  static const dholuo =
      IntronLanguage(code: 'luo', displayName: 'Dholuo (Luo)');

  /// Kanuri.
  static const kanuri = IntronLanguage(code: 'kr', displayName: 'Kanuri');

  /// Kikuyu.
  static const kikuyu = IntronLanguage(code: 'ki', displayName: 'Kikuyu');

  /// Nupe.
  static const nupe = IntronLanguage(code: 'nup', displayName: 'Nupe');

  /// Tigrinya.
  static const tigrinya = IntronLanguage(code: 'ti', displayName: 'Tigrinya');

  /// All documented STT language entries.
  static const List<IntronLanguage> all = <IntronLanguage>[
    afrikaans,
    akan,
    amharic,
    arabic,
    bemba,
    bulgarian,
    czech,
    danish,
    german,
    greek,
    english,
    spanish,
    estonian,
    finnish,
    french,
    fulani,
    fulaniPulaar,
    fulaniPular,
    fulaniAdamawa,
    fulaniNigerian,
    fulaniCentralEasternNiger,
    fulaniBorgu,
    fulaniMaasina,
    ga,
    hausa,
    croatian,
    hungarian,
    igbo,
    italian,
    lithuanian,
    latvian,
    luganda,
    maltese,
    dutch,
    northernSotho,
    nyankole,
    oromo,
    pidgin,
    polish,
    portuguese,
    romanian,
    russian,
    kinyarwanda,
    slovak,
    slovenian,
    shona,
    sotho,
    swedish,
    swahili,
    tswana,
    twi,
    ukrainian,
    wolof,
    xhosa,
    yoruba,
    zulu,
    dholuo,
    kanuri,
    kikuyu,
    nupe,
    tigrinya,
  ];

  /// Languages shown on the documented TTS language/accent page.
  static const List<IntronLanguage> ttsLanguages = <IntronLanguage>[
    afrikaans,
    amharic,
    english,
    hausa,
    igbo,
    kinyarwanda,
    luganda,
    oromo,
    pidgin,
    shona,
    swahili,
    wolof,
    yoruba,
  ];

  /// Returns the documented catalog entry for [code], when known.
  static IntronLanguage? tryParse(String code) {
    final normalized = code.trim().toLowerCase();
    for (final language in all) {
      if (language.code == normalized) {
        return language;
      }
    }
    return null;
  }

  @override
  String toString() => code;
}

/// TTS accent value helper.
///
/// The service requires accent strings and publishes the complete current list
/// at https://docs.voice.intron.io/docs/tts/supported-languages-and-accents.
/// Use [custom] for newly documented values before this SDK catalog is updated.
final class TtsVoiceAccent {
  /// Creates a TTS accent value.
  const TtsVoiceAccent(this.value, {this.displayName});

  /// Creates an accent value from a documented service string.
  const TtsVoiceAccent.custom(String value) : this(value);

  /// Server accent value.
  final String value;

  /// Human-readable accent name, when provided by this SDK catalog.
  final String? displayName;

  /// Accent used by the official TTS examples.
  static const swahili = TtsVoiceAccent('swahili', displayName: 'Swahili');

  /// Accent examples explicitly shown in the current public documentation.
  static const List<TtsVoiceAccent> documentedExamples = <TtsVoiceAccent>[
    swahili,
  ];

  @override
  String toString() => value;
}
