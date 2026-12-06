import '../main.dart';

enum DiscoveryMode { community, family }

class DiscoveryFilters {
  const DiscoveryFilters({
    this.type = 'All',
    this.evidence = 'All',
    this.visibility = 'All',
    this.query = '',
  });
  final String type;
  final String evidence;
  final String visibility;
  final String query;
  DiscoveryFilters copyWith({
    String? type,
    String? evidence,
    String? visibility,
    String? query,
  }) => DiscoveryFilters(
    type: type ?? this.type,
    evidence: evidence ?? this.evidence,
    visibility: visibility ?? this.visibility,
    query: query ?? this.query,
  );
}

class DiscoveryRepository {
  const DiscoveryRepository();

  /// Filters an already-loaded story list (typically from Firestore).
  List<Story> stories({
    required List<Story> source,
    DiscoveryMode mode = DiscoveryMode.community,
    DiscoveryFilters filters = const DiscoveryFilters(),
  }) {
    final modeFiltered = source.where((s) {
      final visibility = s.visibility.toLowerCase();
      if (mode == DiscoveryMode.family) {
        return visibility == 'family' ||
            visibility == 'private' ||
            s.type.toLowerCase() == 'family';
      }
      return visibility != 'private';
    });
    final q = filters.query.trim().toLowerCase();
    return modeFiltered.where((s) {
      final text = '${s.title} ${s.description} ${s.places.join(' ')} ${s.creator}'
          .toLowerCase();
      return (filters.type == 'All' ||
              s.type.toLowerCase() == filters.type.toLowerCase()) &&
          (filters.evidence == 'All' ||
              s.evidence.toLowerCase() == filters.evidence.toLowerCase()) &&
          (filters.visibility == 'All' ||
              s.visibility.toLowerCase() ==
                  filters.visibility.toLowerCase()) &&
          (q.isEmpty || text.contains(q));
    }).toList();
  }

  Map<String, List<Story>> timeline({
    required List<Story> source,
    DiscoveryMode mode = DiscoveryMode.community,
    DiscoveryFilters filters = const DiscoveryFilters(),
  }) {
    final groups = <String, List<Story>>{};
    for (final story in stories(
      source: source,
      mode: mode,
      filters: filters,
    )) {
      final key = story.date == 'Unknown' ? 'Date uncertain' : story.date;
      groups.putIfAbsent(key, () => []).add(story);
    }
    return groups;
  }

  Map<String, List<Story>> clusters(List<Story> stories) {
    final result = <String, List<Story>>{};
    for (final story in stories) {
      for (final place in story.places) {
        result.putIfAbsent(place, () => []).add(story);
      }
    }
    return result;
  }
}
