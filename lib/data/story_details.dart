import 'package:cloud_firestore/cloud_firestore.dart';

const evidenceTypes = <String, String>{
  'firsthand_memory': 'Firsthand memory',
  'oral_account': 'Oral account',
  'documented_fact': 'Documented fact',
  'unverified_story': 'Unverified story',
};

/// Turns a stored value such as `oral_account` into "Oral account".
String displayLabel(Object? raw, {String fallback = ''}) {
  final text = raw is String ? raw.trim().replaceAll('_', ' ') : '';
  if (text.isEmpty) return fallback;
  return '${text[0].toUpperCase()}${text.substring(1)}';
}

const datePrecisions = <String, String>{
  'day': 'Exact day',
  'month': 'Month and year',
  'year': 'Year only',
  'decade': 'Decade',
};

const monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// When a story happened, as precisely as the author knows.
class StoryDate {
  const StoryDate({
    required this.start,
    this.end,
    this.precision = 'year',
    this.approximate = false,
  });

  final String start;
  final String? end;
  final String precision;
  final bool approximate;

  static StoryDate? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final start = _text(raw['start']);
    if (start == null) return null;
    final approximate = raw['kind'] == 'approximate';
    final stored = raw['precision'];
    final String precision;
    if (datePrecisions.containsKey(stored)) {
      precision = stored as String;
    } else if (start.endsWith('s')) {
      precision = 'decade';
    } else if (start.length <= 4) {
      precision = 'year';
    } else {
      // Older approximate dates were month and year, saved as the 1st.
      precision = approximate || start.length <= 7 ? 'month' : 'day';
    }
    return StoryDate(
      start: start,
      end: _text(raw['end']),
      precision: precision,
      approximate: approximate,
    );
  }

  static String? _text(Object? value) {
    final text = value is Timestamp
        ? isoDate(value.toDate())
        : value is String
        ? value.trim()
        : '';
    return text.isEmpty ? null : text;
  }

  Map<String, dynamic> toMap() => {
    'kind': approximate ? 'approximate' : 'exact',
    'precision': precision,
    'start': start,
    'end': ?end,
  };

  String get label {
    final first = formatDate(start, precision);
    final last = end == null ? first : formatDate(end!, precision);
    return '${approximate ? 'About ' : ''}$first'
        '${last == first ? '' : ' to $last'}';
  }
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The text saved for [d], holding no more detail than [precision] allows.
String dateValue(DateTime d, String precision) => switch (precision) {
  'day' => isoDate(d),
  'month' => isoDate(d).substring(0, 7),
  'decade' => (d.year ~/ 10 * 10).toString().padLeft(4, '0'),
  _ => d.year.toString().padLeft(4, '0'),
};

/// Reads a saved date of any precision.
DateTime? parseDateValue(String value) {
  final match = RegExp(
    r'^(\d{4})(?:-(\d{2}))?(?:-(\d{2}))?',
  ).firstMatch(value);
  if (match == null) return null;
  return DateTime(
    int.parse(match[1]!),
    int.parse(match[2] ?? '1'),
    int.parse(match[3] ?? '1'),
  );
}

String formatDate(String value, String precision) {
  final match = RegExp(
    r'^(\d{4})(?:-(\d{2}))?(?:-(\d{2}))?',
  ).firstMatch(value);
  if (match == null) return value;
  final year = match[1]!;
  final month = int.tryParse(match[2] ?? '');
  final day = int.tryParse(match[3] ?? '');
  if (precision == 'decade') return '${year.substring(0, 3)}0s';
  if (precision == 'year' || month == null || month < 1 || month > 12) {
    return year;
  }
  final name = monthNames[month - 1];
  return precision == 'month' || day == null
      ? '$name $year'
      : '$name $day, $year';
}

List<Map<String, dynamic>> storyLocations(Object? raw) => [
  if (raw is List)
    for (final item in raw)
      if (item is Map) Map<String, dynamic>.from(item),
];

String locationLabel(Map<String, dynamic> location) {
  final label = location['label'] as String? ?? 'Unnamed place';
  final precision = location['precision'];
  return precision is String && precision.isNotEmpty
      ? '$label ($precision)'
      : label;
}

const _storyFields = <String, String>{
  'title': 'Title',
  'description': 'Description',
  'storyType': 'Story type',
  'evidenceType': 'Evidence type',
  'sourceNotes': 'Source notes',
  'date': 'Date',
  'locations': 'Locations',
  'visibility': 'Who can see it',
  'status': 'Save state',
};

const _evidenceFields = <String, String>{
  'caption': 'Caption',
  'sourceNote': 'Source note',
  'evidenceType': 'Evidence type',
};

String _display(String field, Object? value) => switch (field) {
  'date' => StoryDate.fromMap(value)?.label ?? '',
  'locations' => storyLocations(value).map(locationLabel).join('; '),
  'storyType' ||
  'evidenceType' ||
  'visibility' ||
  'status' => displayLabel(value),
  _ => value is String ? value : '',
};

/// What differs between two versions, as readable before and after text.
/// Each entry also holds the Firestore field it came from, under `key`.
List<Map<String, String>> describeChanges(
  Map<String, dynamic> before,
  Map<String, dynamic> after, {
  bool evidence = false,
}) => [
  for (final MapEntry(:key, value: name)
      in (evidence ? _evidenceFields : _storyFields).entries)
    if (after.containsKey(key) &&
        _display(key, before[key]) != _display(key, after[key]))
      {
        'key': key,
        'field': name,
        'before': _display(key, before[key]),
        'after': _display(key, after[key]),
      },
];
