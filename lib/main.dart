import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:usa_zipcode_address_lookup/usa_zipcode_address_lookup.dart';

import 'data/auth_repository.dart';
import 'data/evidence_file.dart';
import 'data/story_details.dart';
import 'data/story_repository.dart';
import 'data/family_repository.dart';
import 'data/question_repository.dart';
import 'data/user_repository.dart';
import 'data/timeline_repository.dart';
import 'data/discovery_repository.dart';
import 'data/location_catalog.dart';
import 'firebase_options.dart';
import 'stories/edit_history.dart';
import 'stories/evidence_section.dart';
import 'stories/evidence_sheet.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const KindredApp());
}

class KindredApp extends StatefulWidget {
  const KindredApp({super.key});

  @override
  State<KindredApp> createState() => _KindredAppState();
}

class _KindredAppState extends State<KindredApp> {
  ThemeMode _themeMode = ThemeMode.light;

  static const parchment = Color(0xfff5ecdd);
  static const ink = Color(0xff173b43);
  static const terracotta = Color(0xffc8543d);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kindred',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: ink,
          primary: ink,
          secondary: terracotta,
          surface: parchment,
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: parchment,
        fontFamily: 'Avenir',
        textTheme: const TextTheme(
          headlineMedium: TextStyle(fontFamily: 'Georgia', color: ink),
          headlineSmall: TextStyle(fontFamily: 'Georgia', color: ink),
          titleLarge: TextStyle(fontFamily: 'Georgia', color: ink),
          titleMedium: TextStyle(color: ink),
          bodyLarge: TextStyle(color: Color(0xff38545a)),
        ),
        cardTheme: CardThemeData(
          color: Color(0xfffffbf4),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(18)),
          ),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Color(0xfffffbf4),
          indicatorColor: Color(0xffdbe6df),
        ),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff9fc6a7),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        fontFamily: 'Avenir',
        scaffoldBackgroundColor: const Color(0xff101d20),
        textTheme: const TextTheme(
          headlineMedium: TextStyle(
            fontFamily: 'Georgia',
            color: Color(0xfff5f1e8),
          ),
          headlineSmall: TextStyle(
            fontFamily: 'Georgia',
            color: Color(0xfff5f1e8),
          ),
          titleLarge: TextStyle(
            fontFamily: 'Georgia',
            color: Color(0xfff5f1e8),
          ),
          titleMedium: TextStyle(color: Color(0xfff5f1e8)),
          bodyLarge: TextStyle(color: Color(0xffe2e9e5)),
          bodyMedium: TextStyle(color: Color(0xffd2ded8)),
        ),
        cardTheme: CardThemeData(
          color: Color(0xff1b2d30),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(18)),
          ),
        ),
      ),
      home: HomeShell(
        themeMode: _themeMode,
        onThemeChanged: (mode) => setState(() => _themeMode = mode),
      ),
    );
  }
}

class Story {
  Story({
    required this.title,
    required this.description,
    required this.type,
    required this.evidence,
    required this.date,
    required this.location,
    required this.creator,
    required this.visibility,
    this.storyId,
    this.isRecording = false,
    this.data = const {},
  });

  final String title;
  final String description;
  final String type;
  final String evidence;
  final String date;
  final String location;
  final String creator;
  final String visibility;
  final String? storyId;
  final bool isRecording;

  /// The saved Firestore fields, or empty for a sample story.
  final Map<String, dynamic> data;

  String? get creatorId => data['creatorId'] as String?;

  /// Every place the story names, for grouping on the map.
  Set<String> get places {
    final labels = {
      for (final place in storyLocations(data['locations']))
        place['label'] as String? ?? 'Unnamed place',
    };
    return labels.isEmpty ? {location} : labels;
  }
}

final mockStories = <Story>[
  Story(
    title: 'Sunday noodles near the old railway',
    description:
        'A family recipe and the neighborhood where it became a tradition.',
    type: 'Family',
    evidence: 'Oral account',
    date: '1968',
    location: 'Oakland Chinatown',
    creator: 'Maya Chen',
    visibility: 'Family',
    isRecording: true,
  ),
  Story(
    title: 'The market fire of 1968',
    description: 'Lina remembers the night the neighborhood market burned.',
    type: 'Local',
    evidence: 'Firsthand memory',
    date: '1968',
    location: 'Oakland, California',
    creator: 'Lina Chen',
    visibility: 'Public',
  ),
  Story(
    title: 'The lantern under the bridge',
    description: 'A story passed between neighbors that still needs supporting evidence.',
    type: 'Local',
    evidence: 'Unverified story',
    date: 'Unknown',
    location: 'East Bay',
    creator: 'Maya Chen',
    visibility: 'Private',
  ),
];

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selected = 0;
  StreamSubscription<User?>? _authChanges;

  @override
  void initState() {
    super.initState();
    if (Firebase.apps.isEmpty) return;
    // Saves the email of people who were already signed in before it was stored.
    _authChanges = AuthRepository().watchAuthState().listen((user) {
      if (user != null) AuthRepository().ensureUserProfile(user).ignore();
    });
  }

  @override
  void dispose() {
    _authChanges?.cancel();
    super.dispose();
  }

  void _openStory(Story story) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => StoryDetail(story: story)));
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      Slice3Explore(onStoryTap: _openStory),
      CreatePage(
        onStoryCreated: (story) {
          setState(() {
            if (Firebase.apps.isEmpty ||
                FirebaseAuth.instance.currentUser == null) {
              mockStories.insert(0, story);
            }
            _selected = 0;
          });
        },
      ),
      const FamiliesPage(),
      ProfilePage(
        themeMode: widget.themeMode,
        onThemeChanged: widget.onThemeChanged,
      ),
    ];
    return Scaffold(
      body: SafeArea(child: pages[_selected]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selected,
        onDestinationSelected: (index) => setState(() => _selected = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore),
            label: 'Explore',
          ),
          NavigationDestination(
            icon: Icon(Icons.add_circle_outline),
            selectedIcon: Icon(Icons.add_circle),
            label: 'Create',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Families',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

class Slice3Explore extends StatefulWidget {
  const Slice3Explore({super.key, required this.onStoryTap});
  final ValueChanged<Story> onStoryTap;
  @override
  State<Slice3Explore> createState() => _Slice3ExploreState();
}

class _Slice3ExploreState extends State<Slice3Explore> {
  final _repository = const DiscoveryRepository();
  Stream<List<Story>> _stream = const Stream.empty();
  StreamSubscription<User?>? _authSubscription;
  String? _uid;
  var _map = true;
  var _mode = DiscoveryMode.community;
  var _filters = const DiscoveryFilters();
  var _showFilters = false;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (Firebase.apps.isNotEmpty) {
      _uid = FirebaseAuth.instance.currentUser?.uid;
      _authSubscription = FirebaseAuth.instance.authStateChanges().listen((
        user,
      ) {
        if (!mounted || user?.uid == _uid) return;
        setState(() {
          _uid = user?.uid;
          _stream = _storyStream();
        });
      });
    }
    _stream = _storyStream();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _search.dispose();
    super.dispose();
  }

  Stream<List<Story>> _storyStream() {
    if (Firebase.apps.isEmpty) return Stream.value(mockStories);
    final uid = _uid;
    if (_mode == DiscoveryMode.family && uid == null) {
      return Stream.value(const []);
    }
    final repository = FirestoreStoryRepository();
    final docs = _mode == DiscoveryMode.family
        ? repository.watchFamilyStories(uid!)
        : repository.watchPublicStories();
    return docs.map((list) => list.map(_storyFromDocument).toList());
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Story>>(
      // A new key drops the previous mode's or account's stories and errors.
      key: ValueKey((_mode, _uid)),
      stream: _stream,
      builder: (context, snapshot) {
        final source = snapshot.data ?? const <Story>[];
        final stories = _repository.stories(
          source: source,
          mode: _mode,
          filters: _filters,
        );
        final timeline = _repository.timeline(
          source: source,
          mode: _mode,
          filters: _filters,
        );
        final clusters = _repository.clusters(stories);

        final bodyChildren = <Widget>[
          Text(
            'Kindred',
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Explore the stories held by a place and its people.',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 14),
          const Card(
            child: ListTile(
              leading: Icon(Icons.auto_awesome_outlined),
              title: Text('Today’s question'),
              subtitle: Text(
                'What is a meal that takes you back to a particular place or person?',
              ),
            ),
          ),
          const SizedBox(height: 18),
          SegmentedButton<DiscoveryMode>(
            segments: const [
              ButtonSegment(
                value: DiscoveryMode.community,
                label: Text('Community'),
              ),
              ButtonSegment(
                value: DiscoveryMode.family,
                label: Text('Family'),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (v) => setState(() {
              _mode = v.first;
              _stream = _storyStream();
            }),
          ),
          const SizedBox(height: 12),
          SearchBar(
            controller: _search,
            hintText: 'Search stories, places, people',
            leading: const Icon(Icons.search),
            onChanged: (v) =>
                setState(() => _filters = _filters.copyWith(query: v)),
            trailing: [
              IconButton(
                tooltip: 'Show filters',
                onPressed: () => setState(() => _showFilters = !_showFilters),
                icon: const Icon(Icons.tune),
              ),
            ],
          ),
          if (_showFilters) _filterPanel(),
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: true,
                icon: Icon(Icons.map_outlined),
                label: Text('Map'),
              ),
              ButtonSegment(
                value: false,
                icon: Icon(Icons.timeline_outlined),
                label: Text('Timeline'),
              ),
            ],
            selected: {_map},
            onSelectionChanged: (v) => setState(() => _map = v.first),
          ),
          const SizedBox(height: 12),
        ];

        if (snapshot.hasError) {
          bodyChildren.add(
            Card(
              child: ListTile(
                leading: const Icon(Icons.cloud_off_outlined),
                title: const Text('Could not load stories'),
                subtitle: Text('${snapshot.error}'),
              ),
            ),
          );
        } else if (!snapshot.hasData) {
          bodyChildren.add(
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        } else if (_mode == DiscoveryMode.family &&
            Firebase.apps.isNotEmpty &&
            _uid == null) {
          bodyChildren.add(
            const Card(
              child: ListTile(
                leading: Icon(Icons.lock_outline),
                title: Text('Sign in to see family stories'),
                subtitle: Text(
                  'Family and private stories appear here after you sign in.',
                ),
              ),
            ),
          );
        } else if (stories.isEmpty) {
          bodyChildren.add(
            const Card(
              child: ListTile(
                leading: Icon(Icons.search_off),
                title: Text('No stories match these filters'),
                subtitle: Text(
                  'Publish a public story, or try widening your search.',
                ),
              ),
            ),
          );
        } else if (_map) {
          bodyChildren.addAll([
            Semantics(
              label: 'Accessible story list',
              header: true,
              child: const Text(
                'Story locations',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 8),
            ...clusters.entries.map(
              (entry) => Card(
                child: ExpansionTile(
                  leading: const Icon(Icons.location_on_outlined),
                  title: Text(
                    '${entry.key} · ${entry.value.length} ${entry.value.length == 1 ? 'story' : 'stories'}',
                  ),
                  subtitle: const Text('Grouped nearby stories'),
                  children: entry.value
                      .map(
                        (s) => ListTile(
                          title: Text(s.title),
                          subtitle: Text('${s.date} · ${s.visibility}'),
                          onTap: () => widget.onStoryTap(s),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ]);
        } else {
          bodyChildren.addAll([
            Semantics(
              label: 'Accessible timeline story list',
              header: true,
              child: const Text(
                'Timeline',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            ...timeline.entries.map(
              (entry) => Card(
                child: ExpansionTile(
                  leading: const Icon(Icons.event_outlined),
                  title: Text(entry.key),
                  subtitle: Text(
                    '${entry.value.length} ${entry.value.length == 1 ? 'story' : 'stories'}',
                  ),
                  children: entry.value
                      .map(
                        (s) => ListTile(
                          title: Text(s.title),
                          subtitle: Text(
                            '${s.type} · ${s.evidence} · ${s.visibility}',
                          ),
                          onTap: () => widget.onStoryTap(s),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ]);
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          children: bodyChildren,
        );
      },
    );
  }

  Widget _filterPanel() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _choice('Type', _filters.type, [
            'All',
            'Family',
            'Local',
            'Cultural',
          ]),
          _choice('Evidence', _filters.evidence, [
            'All',
            'Oral account',
            'Firsthand memory',
            'Unverified story',
          ]),
          _choice('Visibility', _filters.visibility, [
            'All',
            'Public',
            'Family',
            'Private',
          ]),
        ],
      ),
    ),
  );

  Widget _choice(String label, String value, List<String> values) =>
      DropdownButton<String>(
        value: value,
        hint: Text(label),
        items: values
            .map((v) => DropdownMenuItem(value: v, child: Text('$label: $v')))
            .toList(),
        onChanged: (v) {
          if (v == null) return;
          setState(
            () => _filters = label == 'Type'
                ? _filters.copyWith(type: v)
                : label == 'Evidence'
                ? _filters.copyWith(evidence: v)
                : _filters.copyWith(visibility: v),
          );
        },
      );
}

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key, required this.onStoryTap});
  final ValueChanged<Story> onStoryTap;

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  bool _map = false;
  final bool _live = Firebase.apps.isNotEmpty;
  String _filter = 'All';

  @override
  Widget build(BuildContext context) {
    final stories = _filter == 'All'
        ? mockStories
        : mockStories.where((s) => s.type == _filter).toList();
    final firebaseReady = Firebase.apps.isNotEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      children: [
        Text(
          'Kindred',
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Small histories, held together.',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Today’s question',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: Firebase.apps.isEmpty
                      ? const Stream<
                          QuerySnapshot<Map<String, dynamic>>
                        >.empty()
                      : QuestionRepository().watchRecentQuestions(),
                  builder: (context, snapshot) {
                    final question =
                        snapshot.data?.docs.firstOrNull?.data()['prompt']
                            as String?;
                    return Text(
                      question ?? 'What is a meal that takes you back to a particular place or person?',
                      style: Theme.of(context).textTheme.titleMedium,
                    );
                  },
                ),
                const SizedBox(height: 14),
                FilledButton.tonalIcon(
                  onPressed: () {},
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Answer question'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 22),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          runSpacing: 12,
          children: [
            Text(
              _map ? 'History map' : 'Recent stories',
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            Row(
              children: [
                if (!firebaseReady)
                  FilterChip(
                    label: const Text('Offline sample'),
                    selected: !_live,
                    onSelected: (_) {},
                  ),
                const SizedBox(width: 8),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.view_agenda_outlined),
                      label: Text('Feed'),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.map_outlined),
                      label: Text('Map'),
                    ),
                  ],
                  selected: {_map},
                  onSelectionChanged: (v) => setState(() => _map = v.first),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_map)
          firebaseReady ? LiveStoryMap(filter: _filter) : const MapPreview()
        else ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ['All', 'Family', 'Local', 'Cultural']
                  .map(
                    (f) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(f),
                        selected: _filter == f,
                        onSelected: (_) => setState(() => _filter = f),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 12),
          if (firebaseReady) ...[
            if (FirebaseAuth.instance.currentUser != null)
              LiveOwnStoryFeed(onStoryTap: widget.onStoryTap, filter: _filter),
            LiveStoryFeed(onStoryTap: widget.onStoryTap, filter: _filter),
            const TimelineLive(),
          ] else
            ...stories.map(
              (story) => StoryCard(
                story: story,
                onTap: () => widget.onStoryTap(story),
              ),
            ),
        ],
      ],
    );
  }
}

class LiveStoryFeed extends StatelessWidget {
  const LiveStoryFeed({
    super.key,
    required this.onStoryTap,
    required this.filter,
  });

  final ValueChanged<Story> onStoryTap;
  final String filter;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: FirestoreStoryRepository().watchPublicStories(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Card(
            child: ListTile(
              leading: const Icon(Icons.cloud_off_outlined),
              title: const Text('Public stories unavailable'),
              subtitle: Text('${snapshot.error}'),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(30),
              child: CircularProgressIndicator(),
            ),
          );
        }
        final docs = snapshot.data!
            .where(
              (doc) =>
                  filter == 'All' ||
                  (doc.data()['storyType'] as String? ?? '').toLowerCase() ==
                      filter.toLowerCase(),
            )
            .toList();
        if (docs.isEmpty) {
          return const Card(
            child: ListTile(
              title: Text('No public stories yet'),
              subtitle: Text(
                'Publish a story with visibility Public to see it here.',
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Public stories',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            ...docs.map((doc) {
              final story = _storyFromDocument(doc);
              return StoryCard(story: story, onTap: () => onStoryTap(story));
            }),
          ],
        );
      },
    );
  }
}

class LiveOwnStoryFeed extends StatelessWidget {
  const LiveOwnStoryFeed({
    super.key,
    required this.onStoryTap,
    required this.filter,
  });

  final ValueChanged<Story> onStoryTap;
  final String filter;

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const Card(
        child: ListTile(
          title: Text('Sign in to see your private stories'),
          subtitle: Text('Your own posts appear here after you sign in.'),
        ),
      );
    }
    return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: FirestoreStoryRepository().watchStoriesForCreator(user.uid),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Card(
            child: ListTile(
              leading: const Icon(Icons.error_outline),
              title: const Text('Could not load your stories'),
              subtitle: Text('${snapshot.error}'),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final stories = snapshot.data!
            .where((doc) {
              final data = doc.data();
              return filter == 'All' ||
                  (data['storyType'] as String? ?? '').toLowerCase() ==
                      filter.toLowerCase();
            })
            .map(_storyFromDocument)
            .toList();
        if (stories.isEmpty) {
          return const Card(
            child: ListTile(
              title: Text('No stories of yours yet'),
              subtitle: Text('Create a public or private story to see it here.'),
            ),
          );
        }
        return Card(
          child: Column(
            children: [
              const ListTile(
                title: Text(
                  'Your stories',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  'Includes private posts (only you and listed family)',
                ),
              ),
              ...stories.map(
                (story) => ListTile(
                  title: Text(story.title),
                  subtitle: Text(
                    '${story.visibility} · ${story.type} · ${story.date}',
                  ),
                  onTap: () => onStoryTap(story),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

String _displayVisibility(String? raw) {
  if (raw == null || raw.isEmpty) return 'Private';
  return '${raw[0].toUpperCase()}${raw.substring(1).toLowerCase()}';
}

Story _storyFromDocument(DocumentSnapshot<Map<String, dynamic>> doc) {
  final data = doc.data() ?? const <String, dynamic>{};
  final locations = storyLocations(data['locations']);
  final username = data['creatorUsername'] as String?;
  return Story(
    storyId: doc.id,
    title: data['title'] as String? ?? 'Untitled story',
    description: data['description'] as String? ?? '',
    type: displayLabel(data['storyType'], fallback: 'Personal'),
    evidence: displayLabel(data['evidenceType'], fallback: 'Oral account'),
    date: StoryDate.fromMap(data['date'])?.label ?? 'Unknown',
    location: locations.isEmpty
        ? 'Location not added'
        : locations.first['label'] as String? ?? 'Unnamed place',
    creator: username == null ? 'Kindred storyteller' : '@$username',
    visibility: _displayVisibility(data['visibility'] as String?),
    data: data,
  );
}

class LiveStoryMap extends StatelessWidget {
  const LiveStoryMap({super.key, required this.filter});
  final String filter;
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
        stream: FirestoreStoryRepository().watchPublicStories(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return ListTile(
              leading: const Icon(Icons.cloud_off),
              title: const Text('Live map unavailable'),
              subtitle: Text('${snapshot.error}'),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final count = snapshot.data!
              .where(
                (doc) =>
                    filter == 'All' ||
                    (doc.data()['storyType'] as String? ?? '').toLowerCase() ==
                        filter.toLowerCase(),
              )
              .length;
          return Container(
            height: 360,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Center(
              child: Text(
                '$count live stories\nMap coordinates will render here',
                textAlign: TextAlign.center,
              ),
            ),
          );
        },
      );
}

class TimelineLive extends StatelessWidget {
  const TimelineLive({super.key});
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: TimelineRepository().watchEvents(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const ListTile(
              leading: Icon(Icons.cloud_off),
              title: Text('Timeline unavailable'),
            );
          }
          if (!snapshot.hasData) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator(),
            );
          }
          if (snapshot.data!.docs.isEmpty) return const SizedBox.shrink();
          return Card(
            child: Column(
              children: [
                const ListTile(
                  title: Text(
                    'Timeline',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                ...snapshot.data!.docs
                    .take(5)
                    .map(
                      (doc) => ListTile(
                        leading: const Icon(Icons.event_outlined),
                        title: Text(
                          doc.data()['title'] as String? ?? 'A timeline event',
                        ),
                        subtitle: Text(
                          doc.data()['description'] as String? ?? '',
                        ),
                      ),
                    ),
              ],
            ),
          );
        },
      );
}

class MapPreview extends StatelessWidget {
  const MapPreview({super.key});
  @override
  Widget build(BuildContext context) => Container(
    height: 360,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Stack(
      children: [
        Center(
          child: Icon(
            Icons.map_outlined,
            size: 92,
            color: Theme.of(context).colorScheme.primary.withValues(alpha: .35),
          ),
        ),
        const Positioned(
          top: 70,
          left: 70,
          child: MapPin(label: 'Market fire'),
        ),
        const Positioned(
          top: 180,
          right: 65,
          child: MapPin(label: 'Sunday noodles'),
        ),
        const Positioned(
          bottom: 58,
          left: 110,
          child: MapPin(label: 'Lantern story'),
        ),
        Positioned(
          left: 16,
          bottom: 16,
          child: Text(
            '3 stories in the East Bay',
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
      ],
    ),
  );
}

class MapPin extends StatelessWidget {
  const MapPin({super.key, required this.label});
  final String label;
  @override
  Widget build(BuildContext context) =>
      Chip(avatar: const Icon(Icons.location_on, size: 18), label: Text(label));
}

class StoryCard extends StatelessWidget {
  const StoryCard({super.key, required this.story, required this.onTap});
  final Story story;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Chip(label: Text(story.type)),
                const Spacer(),
                Text(story.date, style: Theme.of(context).textTheme.labelLarge),
              ],
            ),
            Text(
              story.title,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              story.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 16,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 4),
                Text(story.location),
                const Spacer(),
                Text(
                  story.evidence,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class StoryDetail extends StatefulWidget {
  const StoryDetail({
    super.key,
    required this.story,
    this.repository,
    this.viewerId,
  });
  final Story story;

  /// Tests pass these; the app uses Firebase and the signed-in user.
  final FirestoreStoryRepository? repository;
  final String? viewerId;

  @override
  State<StoryDetail> createState() => _StoryDetailState();
}

class _StoryDetailState extends State<StoryDetail> {
  late final _repository = widget.repository ?? FirestoreStoryRepository();
  late final Stream<Story> _stream = widget.story.storyId == null
      ? const Stream.empty()
      : _repository
            .watchStory(widget.story.storyId!)
            .where((doc) => doc.exists)
            .map(_storyFromDocument);

  String? get _viewerId =>
      widget.viewerId ??
      (Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser?.uid);

  @override
  Widget build(BuildContext context) => StreamBuilder<Story>(
    stream: _stream,
    initialData: widget.story,
    builder: (context, snapshot) => _page(snapshot.data ?? widget.story),
  );

  Widget _page(Story story) {
    final storyId = story.storyId;
    final viewerId = _viewerId;
    final isOwner =
        storyId != null && viewerId != null && story.creatorId == viewerId;
    final editedAt = story.data['editedAt'];
    final sourceNotes = story.data['sourceNotes'] as String? ?? '';
    final locations = storyLocations(story.data['locations']);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Story'),
        actions: [
          if (isOwner)
            IconButton(
              tooltip: 'Edit story',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => StoryForm(
                    story: story,
                    repository: _repository,
                    editorId: viewerId,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Chip(label: Text(story.evidence)),
          const SizedBox(height: 12),
          Text(
            story.title,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          Text(story.description, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 20),
          Card(
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person)),
              title: Text(isOwner ? '${story.creator} (you)' : story.creator),
              subtitle: Text(
                [
                  '${story.type} · ${story.visibility}',
                  if (editedAt is Timestamp)
                    'Edited ${formatDate(isoDate(editedAt.toDate()), 'day')}',
                ].join('\n'),
              ),
            ),
          ),
          const SizedBox(height: 12),
          ListTile(
            leading: const Icon(Icons.calendar_today_outlined),
            title: const Text('When'),
            subtitle: Text(story.date),
          ),
          if (storyId != null)
            EvidenceSection(
              storyId: storyId,
              repository: _repository,
              defaultType: story.data['evidenceType'] as String? ??
                  'oral_account',
              ownerId: isOwner ? viewerId : null,
            ),
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: const Text('Where'),
            subtitle: Text(
              locations.isEmpty
                  ? story.location
                  : locations.map(locationLabel).join('\n'),
            ),
          ),
          if (sourceNotes.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('Source notes'),
              subtitle: Text(sourceNotes),
            ),
          if (isOwner)
            ListTile(
              leading: const Icon(Icons.history),
              title: const Text('Edit history'),
              subtitle: const Text('Only you can see this'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => EditHistoryPage(
                    storyId: storyId,
                    repository: _repository,
                    editor: story.creator,
                  ),
                ),
              ),
            ),
          if (story.isRecording)
            Card(
              child: ListTile(
                leading: const Icon(Icons.graphic_eq),
                title: const Text('Recorded conversation'),
                subtitle: const Text('Original audio is preserved'),
                trailing: IconButton(
                  onPressed: () {},
                  icon: const Icon(Icons.play_circle_outline),
                ),
              ),
            ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.share_outlined),
            label: const Text('Share story'),
          ),
        ],
      ),
    );
  }
}

class CreatePage extends StatelessWidget {
  const CreatePage({super.key, required this.onStoryCreated});
  final ValueChanged<Story> onStoryCreated;
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
    children: [
      Text(
        'Create',
        style: Theme.of(context).textTheme.headlineMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      const Text('Give a memory a place to live.'),
      const SizedBox(height: 24),
      _CreateOption(
        icon: Icons.article_outlined,
        title: 'Share a story',
        subtitle: 'Add a memory, local history, or family account.',
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => StoryForm(onCreated: onStoryCreated),
          ),
        ),
      ),
      _CreateOption(
        icon: Icons.mic_none_outlined,
        title: 'Record an interview',
        subtitle: 'Capture someone telling their story directly.',
        onTap: () => showDialog(
          context: context,
          builder: (_) => const RecordingDialog(),
        ),
      ),
      _CreateOption(
        icon: Icons.question_answer_outlined,
        title: 'Answer today’s question',
        subtitle: 'Write, photograph, or record a response.',
        onTap: () {},
      ),
    ],
  );
}

class _CreateOption extends StatelessWidget {
  const _CreateOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ListTile(
      contentPadding: const EdgeInsets.all(16),
      leading: CircleAvatar(child: Icon(icon)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Text(subtitle),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}

class StoryForm extends StatefulWidget {
  const StoryForm({
    super.key,
    this.onCreated,
    this.story,
    this.repository,
    this.editorId,
  }) : assert(story == null || editorId != null);
  final ValueChanged<Story>? onCreated;

  /// The story to edit, or null to create one.
  final Story? story;
  final FirestoreStoryRepository? repository;
  final String? editorId;
  @override
  State<StoryForm> createState() => _StoryFormState();
}

class _StoryFormState extends State<StoryForm> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _sourceNotes = TextEditingController();
  String _type = 'Family';
  String _evidence = 'Oral account';
  String _visibility = 'Public';
  String _status = 'published';
  final List<EvidenceDraft> _drafts = [];
  double? _uploadProgress;
  String? _publishError;
  // Set once the story itself is saved, so a retry only sends what is missing.
  String? _savedStoryId;
  int _savedFiles = 0;
  String _datePrecision = 'year';
  bool _dateIsGuess = true;
  String _dateShape = 'single';
  final _dateStart = TextEditingController();
  final _dateEnd = TextEditingController();
  String _locationPrecision = '';
  final _latitude = TextEditingController();
  final _longitude = TextEditingController();
  final _zipCode = TextEditingController();
  final _citySearch = TextEditingController();
  final _stateSearch = TextEditingController();
  String _region = 'Northeast';
  bool _lookingUpZip = false;
  String? _locationError;
  final List<Map<String, dynamic>> _locations = [];
  bool _publishing = false;

  bool get _editing => widget.story != null;

  @override
  void initState() {
    super.initState();
    final data = widget.story?.data;
    if (data == null) return;
    _title.text = data['title'] as String? ?? '';
    _description.text = data['description'] as String? ?? '';
    _sourceNotes.text = data['sourceNotes'] as String? ?? '';
    _type = _pickFrom(_storyTypes, data['storyType'], _type);
    _evidence = _pickFrom(
      evidenceTypes.values,
      displayLabel(data['evidenceType']),
      _evidence,
    );
    // Unknown values must never turn a hidden story public.
    _visibility = _pickFrom(_visibilities, data['visibility'], 'Private');
    _status = data['status'] == 'published' ? 'published' : 'draft';
    final date = StoryDate.fromMap(data['date']);
    if (date != null) {
      _datePrecision = date.precision;
      _dateIsGuess = date.approximate;
      _dateShape = date.end == null ? 'single' : 'range';
      _dateStart.text = date.start;
      _dateEnd.text = date.end ?? '';
    }
    _locations.addAll(storyLocations(data['locations']));
  }

  static const _storyTypes = [
    'Family',
    'Local',
    'Cultural',
    'Personal',
    'Oral',
  ];
  static const _visibilities = ['Public', 'Private', 'Family', 'Invited'];

  static String _pickFrom(
    Iterable<String> options,
    Object? value,
    String fallback,
  ) => options.firstWhere(
    (o) => o.toLowerCase() == '$value'.toLowerCase(),
    orElse: () => fallback,
  );

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _sourceNotes.dispose();
    _dateStart.dispose();
    _dateEnd.dispose();
    _latitude.dispose();
    _longitude.dispose();
    _zipCode.dispose();
    _citySearch.dispose();
    _stateSearch.dispose();
    super.dispose();
  }

  String get _evidenceKey => _evidence.toLowerCase().replaceAll(' ', '_');

  String get _descriptionText => _description.text.trim().isEmpty
      ? 'A new Kindred story.'
      : _description.text.trim();

  StoryDate? get _date {
    final start = _dateStart.text;
    if (start.isEmpty) return null;
    final end = _dateShape == 'range' ? _dateEnd.text : '';
    return StoryDate(
      start: start,
      end: end.isEmpty ? null : end,
      precision: _datePrecision,
      approximate: _dateIsGuess,
    );
  }

  /// Returns what must be fixed before saving, or null.
  String? get _problem {
    if (_title.text.trim().isEmpty) return 'Add a story title.';
    final date = _date;
    if (date?.end != null && date!.end!.compareTo(date.start) < 0) {
      return 'The end date is before the start date.';
    }
    if (_dateShape == 'range' && _dateEnd.text.isNotEmpty && date == null) {
      return 'Choose a start date too.';
    }
    return null;
  }

  Future<String?> _username(String uid) async {
    try {
      final profile = await UserRepository().getProfile(uid);
      return profile.data()?['username'] as String?;
    } catch (_) {
      return null; // The story can still be saved without it.
    }
  }

  Future<void> _saveEdits() async => widget.repository!.editStory(
    storyId: widget.story!.storyId!,
    editorId: widget.editorId!,
    before: widget.story!.data,
    // Stories saved before names were shown gain one when they are edited.
    creatorUsername: widget.story!.data['creatorUsername'] == null
        ? await _username(widget.editorId!)
        : null,
    after: {
      'title': _title.text.trim(),
      'description': _description.text.trim(),
      'storyType': _type.toLowerCase(),
      'evidenceType': _evidenceKey,
      'sourceNotes': _sourceNotes.text.trim(),
      'visibility': _visibility.toLowerCase(),
      'status': _status,
      'date': _date?.toMap(),
      'locations': _locations,
    },
  );

  Future<void> _save(User user) async {
    final repository = FirestoreStoryRepository();
    final storyId = _savedStoryId ??= (await repository.createStory(
      creatorId: user.uid,
      creatorUsername: await _username(user.uid),
      title: _title.text.trim(),
      description: _descriptionText,
      storyType: _type.toLowerCase(),
      evidenceType: _evidenceKey,
      visibility: _visibility.toLowerCase(),
      status: _status,
      sourceNotes: _sourceNotes.text.trim(),
      date: _date?.toMap(),
      locations: _locations,
    )).id;
    while (_savedFiles < _drafts.length) {
      await repository.addEvidence(
        storyId: storyId,
        uploadedBy: user.uid,
        draft: _drafts[_savedFiles],
        order: _savedFiles,
        onProgress: (fraction) {
          if (mounted) {
            setState(
              () => _uploadProgress = (_savedFiles + fraction) / _drafts.length,
            );
          }
        },
      );
      _savedFiles++;
    }
  }

  Future<void> _submit() async {
    final navigator = Navigator.of(context);
    final problem = _problem;
    if (problem != null) {
      setState(() => _publishError = problem);
      return;
    }
    if (!_editing &&
        Firebase.apps.isNotEmpty &&
        FirebaseAuth.instance.currentUser == null) {
      navigator.push(MaterialPageRoute(builder: (_) => const AuthPage()));
      return;
    }
    setState(() {
      _publishing = true;
      _publishError = null;
    });
    final user = Firebase.apps.isEmpty
        ? null
        : FirebaseAuth.instance.currentUser;
    try {
      if (_editing) {
        await _saveEdits();
      } else if (user != null) {
        await _save(user);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _publishing = false;
        _publishError = _savedStoryId == null
            ? 'Your story could not be saved. Check your connection and try again.'
            : 'Your story was saved, but some evidence was not. Press again to retry.';
      });
      return;
    }
    widget.onCreated?.call(
      Story(
        title: _title.text.trim(),
        description: _descriptionText,
        type: _type,
        evidence: _evidence,
        date: _date?.label ?? 'Unknown',
        location: _locations.isEmpty
            ? 'Location not added'
            : _locations.first['label'] as String,
        creator: 'Story Keeper',
        visibility: _visibility,
        data: {'locations': List.of(_locations)},
      ),
    );
    if (!mounted) return;
    setState(() => _publishing = false);
    navigator.pop();
  }

  Future<void> _showEvidenceSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => EvidenceSheet(drafts: _drafts, defaultType: _evidenceKey),
    );
    if (mounted) setState(() {});
  }

  void _resetLocationInputs() {
    _latitude.clear();
    _longitude.clear();
    _zipCode.clear();
    _citySearch.clear();
    _stateSearch.clear();
    _region = 'Northeast';
    _locationError = null;
  }

  Future<void> _addLocation() async {
    setState(() => _locationError = null);
    switch (_locationPrecision) {
      case 'exact':
        final lat = double.tryParse(_latitude.text.trim());
        final lng = double.tryParse(_longitude.text.trim());
        if (lat == null || lng == null) {
          setState(
            () => _locationError = 'Enter valid latitude and longitude only.',
          );
          return;
        }
        if (lat < -90 || lat > 90 || lng < -180 || lng > 180) {
          setState(() => _locationError = 'Latitude/longitude out of range.');
          return;
        }
        setState(() {
          _locations.add({
            'label': '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
            'latitude': lat,
            'longitude': lng,
            'precision': 'exact',
          });
          _resetLocationInputs();
        });
        return;
      case 'neighborhood':
        final zip = _zipCode.text.trim();
        if (!RegExp(r'^\d{5}(-\d{4})?$').hasMatch(zip)) {
          setState(() => _locationError = 'Enter a 5-digit US ZIP code only.');
          return;
        }
        setState(() => _lookingUpZip = true);
        try {
          final resolved = await _lookupUsZip(zip.split('-').first);
          if (!mounted) return;
          setState(() {
            _locations.add({
              'label':
                  '${resolved.city}, ${resolved.stateCode.isEmpty ? resolved.stateName : resolved.stateCode} $zip',
              'precision': 'neighborhood',
              'zipCode': zip,
              'city': resolved.city,
              'state': resolved.stateName,
              'stateCode': resolved.stateCode,
            });
            _resetLocationInputs();
            _lookingUpZip = false;
          });
        } catch (error) {
          if (!mounted) return;
          setState(() {
            _lookingUpZip = false;
            _locationError =
                'ZIP lookup failed. Check the code and try again.';
          });
        }
        return;
      case 'city':
        final city = _citySearch.text.trim();
        if (city.isEmpty) {
          setState(() => _locationError = 'Choose or type a city only.');
          return;
        }
        setState(() {
          _locations.add({'label': city, 'precision': 'city', 'city': city});
          _resetLocationInputs();
        });
        return;
      case 'region':
        final state = _stateSearch.text.trim();
        if (state.isEmpty) {
          setState(
            () => _locationError = 'Pick a region and search a state.',
          );
          return;
        }
        setState(() {
          _locations.add({
            'label': '$_region · $state',
            'precision': 'region',
            'region': _region,
            'state': state,
          });
          _resetLocationInputs();
        });
        return;
      default:
        setState(() => _locationError = 'Choose a location precision first.');
    }
  }

  /// Uses usa_zipcode_address_lookup on mobile; Zippopotam on web (package is not web-ready).
  Future<({String city, String stateName, String stateCode})> _lookupUsZip(
    String zip,
  ) async {
    if (!kIsWeb) {
      final found = await USAZipCodeAddressLookup.searchZipcode(zip);
      return (
        city: found.city.trim().isEmpty ? 'Unknown city' : found.city.trim(),
        stateName: found.stateName.trim(),
        stateCode: found.stateCode.trim(),
      );
    }
    final response = await http.get(
      Uri.parse('https://api.zippopotam.us/us/$zip'),
    );
    if (response.statusCode != 200) {
      throw StateError('ZIP not found');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final places = data['places'] as List<dynamic>?;
    if (places == null || places.isEmpty) {
      throw StateError('ZIP not found');
    }
    final place = places.first as Map<String, dynamic>;
    return (
      city: (place['place name'] as String?)?.trim() ?? 'Unknown city',
      stateName: (place['state'] as String?)?.trim() ?? '',
      stateCode: (place['state abbreviation'] as String?)?.trim() ?? '',
    );
  }

  Future<void> _pickDate(TextEditingController target) async {
    var selected = parseDateValue(target.text) ?? DateTime(1968, 1, 1);
    final step = _datePrecision == 'decade' ? 10 : 1;
    const firstYear = 1000;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SizedBox(
        height: 330,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Choose a date',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextButton(
                    onPressed: () {
                      target.text = dateValue(selected, _datePrecision);
                      Navigator.pop(sheetContext);
                    },
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _datePrecision == 'year' || _datePrecision == 'decade'
                  ? CupertinoPicker.builder(
                      itemExtent: 36,
                      scrollController: FixedExtentScrollController(
                        initialItem: (selected.year - firstYear) ~/ step,
                      ),
                      childCount: (DateTime.now().year - firstYear) ~/ step + 1,
                      onSelectedItemChanged: (i) =>
                          selected = DateTime(firstYear + i * step),
                      itemBuilder: (_, i) => Center(
                        child: Text(
                          '${firstYear + i * step}${step == 10 ? 's' : ''}',
                        ),
                      ),
                    )
                  : _datePrecision == 'day'
                  ? CupertinoDatePicker(
                      mode: CupertinoDatePickerMode.date,
                      initialDateTime: selected,
                      minimumDate: DateTime(1000),
                      maximumDate: DateTime(2100),
                      onDateTimeChanged: (value) => selected = value,
                    )
                  : CupertinoDatePicker(
                      mode: CupertinoDatePickerMode.monthYear,
                      initialDateTime: selected,
                      minimumDate: DateTime(1000),
                      maximumDate: DateTime(2100),
                      onDateTimeChanged: (value) =>
                          selected = DateTime(value.year, value.month),
                    ),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _dateField(TextEditingController target, String label) => InkWell(
    onTap: () => _pickDate(target),
    child: InputDecorator(
      isEmpty: target.text.isEmpty,
      decoration: InputDecoration(
        labelText: label,
        hintText: 'Scroll to choose',
        border: const OutlineInputBorder(),
        suffixIcon: target.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear date',
                icon: const Icon(Icons.close),
                onPressed: () => setState(target.clear),
              ),
      ),
      child: Text(
        target.text.isEmpty ? '' : formatDate(target.text, _datePrecision),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_editing ? 'Edit story' : 'Share a story')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        TextField(
          controller: _title,
          decoration: const InputDecoration(
            labelText: 'Story title',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _description,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'What happened?',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 18),
        DropdownButtonFormField<String>(
          initialValue: _type,
          decoration: const InputDecoration(
            labelText: 'Story type',
            border: OutlineInputBorder(),
          ),
          items: _storyTypes
              .map((v) => DropdownMenuItem(value: v, child: Text(v)))
              .toList(),
          onChanged: (v) => setState(() => _type = v!),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _evidence,
          decoration: const InputDecoration(
            labelText: 'What kind of history is this?',
            border: OutlineInputBorder(),
          ),
          items: evidenceTypes.values
              .map((v) => DropdownMenuItem(value: v, child: Text(v)))
              .toList(),
          onChanged: (v) => setState(() => _evidence = v!),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _sourceNotes,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Source notes (optional)',
            hintText: 'How do you know this? Who told you?',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _visibility,
          decoration: const InputDecoration(
            labelText: 'Who can see it?',
            helperText: 'Public: everyone. Private: you and your family members. Family/Invited: listed people only.',
            border: OutlineInputBorder(),
          ),
          items: _visibilities
              .map((v) => DropdownMenuItem(value: v, child: Text(v)))
              .toList(),
          onChanged: (v) => setState(() => _visibility = v!),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _status,
          decoration: const InputDecoration(
            labelText: 'Save state',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'draft', child: Text('Save as draft')),
            DropdownMenuItem(value: 'published', child: Text('Publish now')),
          ],
          onChanged: (v) => setState(() => _status = v!),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _datePrecision,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'How exact is it?',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final MapEntry(:key, :value) in datePrecisions.entries)
                    DropdownMenuItem(value: key, child: Text(value)),
                ],
                onChanged: (v) => setState(() {
                  _datePrecision = v!;
                  // Keep the chosen dates, without inventing detail.
                  for (final field in [_dateStart, _dateEnd]) {
                    final date = parseDateValue(field.text);
                    if (date != null) field.text = dateValue(date, v);
                  }
                }),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _dateShape,
                decoration: const InputDecoration(
                  labelText: 'Period',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'single', child: Text('Date')),
                  DropdownMenuItem(value: 'range', child: Text('Date range')),
                ],
                onChanged: (v) => setState(() => _dateShape = v!),
              ),
            ),
          ],
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('This date is approximate'),
          value: _dateIsGuess,
          onChanged: (v) => setState(() => _dateIsGuess = v!),
        ),
        _dateField(_dateStart, 'Date'),
        if (_dateShape == 'range') ...[
          const SizedBox(height: 10),
          _dateField(_dateEnd, 'End date'),
        ],
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _locationPrecision.isEmpty ? null : _locationPrecision,
          decoration: const InputDecoration(
            labelText: 'Location precision',
            helperText:
                'Exact = lat/long only · Neighborhood = ZIP only · City = city only · Region = region + state',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'exact', child: Text('Exact')),
            DropdownMenuItem(
              value: 'neighborhood',
              child: Text('Neighborhood'),
            ),
            DropdownMenuItem(value: 'city', child: Text('City')),
            DropdownMenuItem(value: 'region', child: Text('Region')),
          ],
          onChanged: (v) => setState(() {
            _locationPrecision = v!;
            _resetLocationInputs();
          }),
        ),
        if (_locationPrecision == 'exact') ...[
          const SizedBox(height: 10),
          TextField(
            controller: _latitude,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            decoration: const InputDecoration(
              labelText: 'Latitude only',
              hintText: 'e.g. 42.3314',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _longitude,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            decoration: const InputDecoration(
              labelText: 'Longitude only',
              hintText: 'e.g. -83.0458',
              border: OutlineInputBorder(),
            ),
          ),
        ],
        if (_locationPrecision == 'neighborhood') ...[
          const SizedBox(height: 10),
          TextField(
            controller: _zipCode,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'ZIP code only',
              hintText: 'e.g. 48201',
              border: OutlineInputBorder(),
            ),
          ),
        ],
        if (_locationPrecision == 'city') ...[
          const SizedBox(height: 10),
          Autocomplete<String>(
            optionsBuilder: (value) =>
                LocationCatalog.citiesMatching(value.text),
            onSelected: (value) => _citySearch.text = value,
            fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
              if (controller.text != _citySearch.text &&
                  _citySearch.text.isNotEmpty &&
                  controller.text.isEmpty) {
                controller.text = _citySearch.text;
              }
              controller.addListener(() => _citySearch.text = controller.text);
              return TextField(
                controller: controller,
                focusNode: focusNode,
                decoration: const InputDecoration(
                  labelText: 'City only',
                  hintText: 'Search Detroit, Miami, San Antonio…',
                  border: OutlineInputBorder(),
                ),
              );
            },
            optionsViewBuilder: (context, onSelected, options) => Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 4,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: 220,
                    maxWidth: 420,
                  ),
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: options
                        .map(
                          (city) => ListTile(
                            title: Text(city),
                            onTap: () => onSelected(city),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ),
          ),
        ],
        if (_locationPrecision == 'region') ...[
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _region,
            decoration: const InputDecoration(
              labelText: 'Region',
              border: OutlineInputBorder(),
            ),
            items: LocationCatalog.regions
                .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                .toList(),
            onChanged: (v) => setState(() => _region = v!),
          ),
          const SizedBox(height: 10),
          Autocomplete<String>(
            optionsBuilder: (value) =>
                LocationCatalog.statesMatching(value.text),
            onSelected: (value) => _stateSearch.text = value,
            fieldViewBuilder: (context, controller, focusNode, onSubmitted) {
              controller.addListener(
                () => _stateSearch.text = controller.text,
              );
              return TextField(
                controller: controller,
                focusNode: focusNode,
                decoration: const InputDecoration(
                  labelText: 'State (search)',
                  hintText: 'Type e.g. Mich',
                  border: OutlineInputBorder(),
                ),
              );
            },
            optionsViewBuilder: (context, onSelected, options) => Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 4,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: 220,
                    maxWidth: 360,
                  ),
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: options
                        .map(
                          (state) => ListTile(
                            title: Text(state),
                            onTap: () => onSelected(state),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ),
          ),
        ],
        if (_locationError != null) ...[
          const SizedBox(height: 8),
          Text(
            _locationError!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        if (_locations.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < _locations.length; i++)
                InputChip(
                  label: Text(
                    '${_locations[i]['precision']}: ${_locations[i]['label']}',
                  ),
                  onDeleted: () => setState(() => _locations.removeAt(i)),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.secondary,
            foregroundColor: Theme.of(context).colorScheme.onSecondary,
            minimumSize: const Size.fromHeight(72),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          onPressed: _lookingUpZip ? null : _addLocation,
          icon: _lookingUpZip
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.add_location_alt, size: 28),
          label: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _lookingUpZip
                    ? 'Looking up ZIP…'
                    : 'Add location (${_locations.length})',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Text(
                'Press here to add location after filling in details',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (_editing)
          const Text('Add or change evidence on the story page.')
        else
          OutlinedButton.icon(
            onPressed: _publishing || _savedStoryId != null
                ? null
                : _showEvidenceSheet,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: Text(
              _drafts.isEmpty
                  ? 'Add photos, audio, video or documents'
                  : 'Evidence (${_drafts.length})',
            ),
          ),
        if (_publishError != null) ...[
          const SizedBox(height: 12),
          Text(
            _publishError!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        const SizedBox(height: 24),
        if (_publishing && _uploadProgress != null) ...[
          LinearProgressIndicator(value: _uploadProgress),
          const SizedBox(height: 8),
        ],
        FilledButton(
          onPressed: _publishing ? null : _submit,
          child: Text(
            _publishing
                ? 'Saving…'
                : _editing
                ? 'Save changes'
                : _status == 'draft'
                ? 'Save draft'
                : 'Publish story',
          ),
        ),
      ],
    ),
  );
}

class RecordingDialog extends StatefulWidget {
  const RecordingDialog({super.key});
  @override
  State<RecordingDialog> createState() => _RecordingDialogState();
}

class _RecordingDialogState extends State<RecordingDialog> {
  bool recording = false;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Record an interview'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Before recording, make sure everyone agrees to be recorded and understands how this story will be shared.',
        ),
        const SizedBox(height: 20),
        Icon(
          recording ? Icons.stop_circle_outlined : Icons.mic_none_outlined,
          size: 64,
        ),
        const SizedBox(height: 8),
        Text(recording ? 'Recording…' : 'Ready to record'),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      FilledButton.icon(
        onPressed: () => setState(() => recording = !recording),
        icon: Icon(recording ? Icons.stop : Icons.mic),
        label: Text(recording ? 'Stop' : 'Start'),
      ),
    ],
  );
}

class FamiliesPage extends StatelessWidget {
  const FamiliesPage({super.key});
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
    children: [
      Text(
        'Families',
        style: Theme.of(context).textTheme.headlineMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      const Text('Public collections, connected by the stories inside them.'),
      const SizedBox(height: 24),
      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FamilyRepository().watchPublicFamilies(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const ListTile(
              leading: Icon(Icons.cloud_off),
              title: Text('Families unavailable'),
              subtitle: Text('Check your connection or permissions.'),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.data!.docs.isEmpty) {
            return const Text('No public family groups yet.');
          }
          return Column(
            children: snapshot.data!.docs.map((doc) {
              final data = doc.data();
              return Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(18),
                  leading: const CircleAvatar(
                    child: Icon(Icons.people_outline),
                  ),
                  title: Text(
                    data['name'] as String? ?? 'Unnamed family',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    data['description'] as String? ??
                        'A public collection of stories.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                ),
              );
            }).toList(),
          );
        },
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () {},
        icon: const Icon(Icons.add),
        label: const Text('Create a family group'),
      ),
    ],
  );
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
  });
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
    children: [
      Text(
        'Profile',
        style: Theme.of(context).textTheme.headlineMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 20),
      StreamBuilder<User?>(
        stream: Firebase.apps.isEmpty
            ? const Stream<User?>.empty()
            : AuthRepository().watchAuthState(),
        builder: (context, authSnapshot) {
          final uid = authSnapshot.data?.uid;
          if (uid == null) {
            return const Card(
              child: ListTile(
                leading: CircleAvatar(child: Icon(Icons.person)),
                title: Text('Story keeper'),
                subtitle: Text('Sign in to load your profile.'),
              ),
            );
          }
          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: UserRepository().watchProfile(uid),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const ListTile(
                  leading: Icon(Icons.cloud_off),
                  title: Text('Profile unavailable'),
                );
              }
              final data = snapshot.data?.data();
              final username = data?['username'] as String?;
              return Card(
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.person)),
                  title: Text(
                    data?['displayName'] as String? ?? 'Story keeper',
                  ),
                  subtitle: Text(
                    username != null
                        ? '@$username'
                        : data?['preferredLanguage'] as String? ?? 'English',
                  ),
                  trailing: data == null || username != null
                      ? null
                      : TextButton(
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => UsernameDialog(userId: uid),
                          ),
                          child: const Text('Choose username'),
                        ),
                ),
              );
            },
          );
        },
      ),
      const SizedBox(height: 12),
      StreamBuilder<User?>(
        stream: Firebase.apps.isEmpty
            ? const Stream<User?>.empty()
            : AuthRepository().watchAuthState(),
        builder: (context, snapshot) {
          final user = snapshot.data;
          if (user == null) {
            return FilledButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AuthPage()),
              ),
              icon: const Icon(Icons.login),
              label: const Text('Sign in or create account'),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: () => AuthRepository().signOut(),
                icon: const Icon(Icons.logout),
                label: Text('Sign out ${user.email ?? ''}'),
              ),
              if (!user.providerData.any((p) => p.providerId == 'google.com'))
                TextButton.icon(
                  onPressed: () => _connectGoogle(context),
                  icon: const Icon(Icons.link),
                  label: const Text('Connect Google sign-in'),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 20),
      Text(
        'Appearance',
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
      SegmentedButton<ThemeMode>(
        segments: const [
          ButtonSegment(value: ThemeMode.system, label: Text('System')),
          ButtonSegment(value: ThemeMode.light, label: Text('Light')),
          ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
        ],
        selected: {themeMode},
        onSelectionChanged: (selection) => onThemeChanged(selection.first),
      ),
      const Divider(),
      const ListTile(
        leading: Icon(Icons.lock_outline),
        title: Text('Privacy and sharing'),
        trailing: Icon(Icons.chevron_right),
      ),
      const ListTile(
        leading: Icon(Icons.help_outline),
        title: Text('Help and feedback'),
        trailing: Icon(Icons.chevron_right),
      ),
    ],
  );
}

Future<void> _connectGoogle(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  String message;
  try {
    await AuthRepository().connectGoogle();
    message = 'Google connected. You can sign in either way.';
  } on FirebaseAuthException catch (error) {
    message = error.message ?? error.code;
  } catch (error) {
    message = 'Could not connect Google: $error';
  }
  messenger.showSnackBar(SnackBar(content: Text(message)));
}

/// Shown after a Google sign-in that removed an unverified account's password.
class RestorePasswordDialog extends StatefulWidget {
  const RestorePasswordDialog({
    super.key,
    required this.auth,
    required this.user,
  });
  final AuthRepository auth;
  final User user;

  @override
  State<RestorePasswordDialog> createState() => _RestorePasswordDialogState();
}

class _RestorePasswordDialogState extends State<RestorePasswordDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.pop(context);
    } on FirebaseException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Keep your password'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Your email was not verified yet, so signing in with Google turned off your password. Enter a password to keep using both.',
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _password,
          obscureText: true,
          decoration: InputDecoration(
            labelText: 'Password',
            errorText: _error,
            border: const OutlineInputBorder(),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _busy
            ? null
            : () => _run(() => widget.auth.forgetPassword(widget.user)),
        child: const Text('Use Google only'),
      ),
      FilledButton(
        onPressed: _busy
            ? null
            : () => _run(
                () => widget.auth.restorePassword(widget.user, _password.text),
              ),
        child: const Text('Save password'),
      ),
    ],
  );
}

/// Lets accounts without a username (Google or older ones) pick theirs.
class UsernameDialog extends StatefulWidget {
  const UsernameDialog({
    super.key,
    required this.userId,
    this.initial = '',
    this.error,
  });
  final String userId;
  final String initial;
  final String? error;

  @override
  State<UsernameDialog> createState() => _UsernameDialogState();
}

class _UsernameDialogState extends State<UsernameDialog> {
  late final _username = TextEditingController(text: widget.initial);
  late String? _error = widget.error;
  bool _busy = false;

  @override
  void dispose() {
    _username.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final problem = usernameError(_username.text);
    setState(() {
      _error = problem;
      _busy = problem == null;
    });
    if (problem != null) return;
    String? error;
    try {
      await UserRepository().claimUsername(widget.userId, _username.text);
    } on UsernameTakenException {
      error = UsernameTakenException.message;
    } catch (_) {
      error = 'Could not save your username. Try again.';
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Choose a username'),
    content: TextField(
      controller: _username,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: 'Username',
        prefixText: '@',
        helperText: 'People use this to add you. It can’t be changed later.',
        helperMaxLines: 2,
        errorText: _error,
        errorMaxLines: 2,
        border: const OutlineInputBorder(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Later'),
      ),
      FilledButton(
        onPressed: _busy ? null : _save,
        child: const Text('Save'),
      ),
    ],
  );
}

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _email = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;
  String? _error;

  /// Saves the username typed at sign-up, or asks for one if there is none yet.
  Future<void> _ensureUsername(User user, {String typed = ''}) async {
    final users = UserRepository();
    String? problem;
    try {
      if (await users.hasUsername(user.uid)) return;
      if (typed.isNotEmpty) {
        await users.claimUsername(user.uid, typed);
        return;
      }
    } on UsernameTakenException {
      problem = UsernameTakenException.message;
    } catch (_) {
      // The account already exists, so the dialog below handles the retry.
      problem = 'Could not save your username. Try again.';
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          UsernameDialog(userId: user.uid, initial: typed, error: problem),
    );
  }

  Future<void> _submit() async {
    final username = _username.text;
    final problem = _register ? usernameError(username) : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = AuthRepository();
      if (_register) {
        if (!await UserRepository().isUsernameAvailable(username)) {
          throw const UsernameTakenException();
        }
        final result = await auth.register(
          email: _email.text.trim(),
          password: _password.text,
        );
        await _ensureUsername(result.user!, typed: username);
      } else {
        final result = await auth.signIn(
          email: _email.text.trim(),
          password: _password.text,
        );
        await _ensureUsername(result.user!);
      }
      if (mounted) Navigator.pop(context);
    } on GoogleOnlyAccountException {
      if (mounted) {
        setState(
          () => _error = 'Sign in with Google please.',
        );
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) setState(() => _error = authErrorMessage(error));
    } on UsernameTakenException {
      if (mounted) setState(() => _error = UsernameTakenException.message);
    } on FirebaseException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    if (_email.text.trim().isEmpty) {
      setState(() => _error = 'Enter your email first.');
      return;
    }
    try {
      await AuthRepository().sendPasswordReset(_email.text.trim());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Password reset email sent.')),
        );
      }
    } on FirebaseAuthException catch (error) {
      setState(() => _error = error.message ?? error.code);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = AuthRepository();
      final user = (await auth.signInWithGoogle()).user!;
      if (await auth.lostPassword(user) && mounted) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => RestorePasswordDialog(auth: auth, user: user),
        );
      }
      await _ensureUsername(user);
      if (mounted) Navigator.pop(context);
    } on FirebaseAuthException catch (error) {
      if (mounted) setState(() => _error = error.message ?? error.code);
    } on GoogleSignInException catch (error) {
      if (mounted) {
        setState(() => _error = error.description ?? error.code.name);
      }
    } on UnsupportedError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'Google sign-in failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_register ? 'Create account' : 'Sign in')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (_register) ...[
          TextField(
            controller: _username,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Username',
              prefixText: '@',
              helperText:
                  'People use this to add you. It can’t be changed later.',
              helperMaxLines: 2,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
        ],
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _password,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Password',
            border: OutlineInputBorder(),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(
            _busy ? 'Please wait…' : (_register ? 'Create account' : 'Sign in'),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy ? null : _signInWithGoogle,
          icon: const Icon(Icons.login),
          label: const Text('Continue with Google'),
        ),
        if (!_register)
          TextButton(
            onPressed: _busy ? null : _resetPassword,
            child: const Text('Forgot password?'),
          ),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() => _register = !_register),
          child: Text(
            _register
                ? 'Already have an account? Sign in'
                : 'New to Kindred? Create an account',
          ),
        ),
      ],
    ),
  );
}
