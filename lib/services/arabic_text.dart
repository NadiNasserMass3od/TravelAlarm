/// Folds Arabic and Latin place names into one comparable search key.
abstract final class ArabicText {
  static final RegExp _diacritics = RegExp(r'[\u064B-\u065F\u0670\u0640]');
  static final RegExp _arabicIndicDigits = RegExp(r'[\u0660-\u0669]');
  static final RegExp _nonWord = RegExp(r'[^0-9a-z\u0600-\u06FF]+');
  static final RegExp _spaces = RegExp(r'\s+');

  static const Map<String, String> _letterFolds = {
    'أ': 'ا',
    'إ': 'ا',
    'آ': 'ا',
    'ٱ': 'ا',
    'ى': 'ي',
    'ة': 'ه',
    'ؤ': 'و',
    'ئ': 'ي',
  };

  static const Map<String, String> _latinFolds = {
    'ā': 'a',
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ä': 'a',
    'ã': 'a',
    'å': 'a',
    'ē': 'e',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'ī': 'i',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ı': 'i',
    'ō': 'o',
    'ó': 'o',
    'ò': 'o',
    'ô': 'o',
    'ö': 'o',
    'õ': 'o',
    'ū': 'u',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
    'š': 's',
    'ž': 'z',
    'ğ': 'g',
    'ḥ': 'h',
    'ṣ': 's',
    'ṭ': 't',
    'ḍ': 'd',
    'ẓ': 'z',
    'ḏ': 'd',
    'ṯ': 't',
    'ʿ': '',
    'ʾ': '',
    '’': '',
    '‘': '',
    '`': '',
    "'": '',
  };

  static String normalize(String value) {
    var text = value.toLowerCase();
    text = text.replaceAll(_diacritics, '');
    _letterFolds.forEach((source, target) {
      text = text.replaceAll(source, target);
    });
    text = text.replaceAllMapped(
      _arabicIndicDigits,
      (match) => String.fromCharCode(match[0]!.codeUnitAt(0) - 0x0660 + 0x30),
    );
    final folded = StringBuffer();
    for (final rune in text.runes) {
      final character = String.fromCharCode(rune);
      folded.write(_latinFolds[character] ?? character);
    }
    text = folded.toString().replaceAll(_nonWord, ' ').trim();
    return text.replaceAll(_spaces, ' ');
  }
}
