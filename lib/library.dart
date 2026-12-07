import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'design.dart';
import 'erp.dart';
import 'question_bank.dart';

Future<void> openExternal(BuildContext context, Uri uri) async {
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (_) {
    // A suitable browser may be unavailable on this device.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('The link could not be opened.')),
    );
  }
}

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  static const branches = [
    'CSE',
    'IT',
    'ECE',
    'EE',
    'CIVIL',
    'ME',
    'CSE (AI & ML)',
    'CSE (Data Science)',
  ];
  String? course;
  String? year;
  String? branch;

  @override
  Widget build(BuildContext context) => StudyBody(
    children: [
      Spotlight(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.auto_stories_outlined, color: lime, size: 28),
            const SizedBox(height: 12),
            Text(
              'Study library',
              style: Theme.of(
                context,
              ).textTheme.headlineLarge?.copyWith(color: heroText),
            ),
            const SizedBox(height: 7),
            Text(
              'B.Tech notes, past papers, syllabi and Quantum guides.',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: heroMuted),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Choose your course',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: course,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Course',
                prefixIcon: Icon(Icons.school_outlined),
              ),
              items: const [
                DropdownMenuItem(value: 'B.Tech', child: Text('B.Tech')),
              ],
              onChanged: (value) => setState(() {
                course = value;
                year = null;
                branch = null;
              }),
            ),
            if (course != null) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: year,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Year or semester',
                  prefixIcon: Icon(Icons.calendar_today_outlined),
                ),
                items:
                    [
                          'First year',
                          for (var number = 3; number <= 8; number++) '$number',
                        ]
                        .map(
                          (item) => DropdownMenuItem(
                            value: item,
                            child: Text(
                              item == 'First year' ? item : 'Semester $item',
                            ),
                          ),
                        )
                        .toList(),
                onChanged: (value) => setState(() {
                  year = value;
                  branch = null;
                }),
              ),
            ],
            if (year != null && year != 'First year') ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(year),
                initialValue: branch,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Branch',
                  prefixIcon: Icon(Icons.account_tree_outlined),
                ),
                items: [
                  for (final item in branches)
                    DropdownMenuItem(value: item, child: Text(item)),
                ],
                onChanged: (value) => setState(() => branch = value),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed:
                  year != null && (year == 'First year' || branch != null)
                  ? () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => MaterialsPage(
                          year: year!,
                          branch: year == 'First year' ? 'Common' : branch!,
                        ),
                      ),
                    )
                  : null,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text('Browse resources')),
                  SizedBox(width: 9),
                  Icon(Icons.arrow_forward_rounded, size: 19),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Tile(
        icon: Icons.fact_check_outlined,
        title: 'Topic-wise past questions',
        subtitle: 'Engineering Mathematics I · Practice by unit',
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const QuestionBankPage(openPaper: openExternal),
          ),
        ),
      ),
    ],
  );
}

enum MaterialType {
  notes('Notes', 'Browse study notes by subject', Icons.note_alt_outlined),
  papers(
    'Previous-year papers',
    'Find exam papers by subject and year',
    Icons.history_edu_outlined,
  ),
  syllabus('Syllabus', 'View the AKTU course outline', Icons.list_alt_outlined),
  quantum(
    'Quantum',
    'Browse guides and important questions',
    Icons.book_outlined,
  );

  const MaterialType(this.title, this.subtitle, this.icon);
  final String title;
  final String subtitle;
  final IconData icon;
}

class MaterialsPage extends StatelessWidget {
  const MaterialsPage({super.key, required this.year, required this.branch});
  final String year;
  final String branch;
  bool get firstYear => year == 'First year';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Library')),
    body: StudyBody(
      children: [
        Section(
          'Resources',
          subtitle:
              'B.Tech · ${firstYear ? 'First year' : 'Semester $year · $branch'}',
        ),
        const SizedBox(height: 18),
        ActionGrid(
          children: [
            for (final type in MaterialType.values)
              ActionCard(
                icon: type.icon,
                title: type.title,
                subtitle: type.subtitle,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => _PublicResources(
                      type: type,
                      year: year,
                      branch: branch,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class _PublicResources extends StatefulWidget {
  const _PublicResources({
    required this.type,
    required this.year,
    required this.branch,
  });
  final MaterialType type;
  final String year;
  final String branch;

  @override
  State<_PublicResources> createState() => _PublicResourcesState();
}

class _PublicResourcesState extends State<_PublicResources> {
  static const _ordinals = ['1st', '2nd', '3rd', '4th'];
  static const _asset = 'assets/aktu-resource-links.json';
  late final Future<String> _index = rootBundle.loadString(_asset);

  Tile _link({
    required String title,
    required String subtitle,
    required Uri url,
  }) => Tile(
    icon: widget.type.icon,
    title: title,
    subtitle: subtitle,
    trailing: const Icon(Icons.open_in_new, size: 19),
    onTap: () => openExternal(context, url),
  );

  @override
  Widget build(BuildContext context) {
    final firstYear = widget.year == 'First year';
    final year = firstYear ? 1 : (int.parse(widget.year) + 1) ~/ 2;
    final ordinal = _ordinals[year - 1];
    final subtitle = firstYear
        ? 'B.Tech · First year'
        : 'B.Tech · Semester ${widget.year} · ${widget.branch}';
    if (widget.type == MaterialType.syllabus) {
      return Scaffold(
        appBar: AppBar(title: const Text('Library')),
        body: StudyBody(
          children: [
            Section(widget.type.title, subtitle: subtitle),
            const SizedBox(height: 17),
            _link(
              title: '$ordinal-year syllabus by branch',
              subtitle: 'Browse the university PDFs indexed by Ryzenstudy',
              url: Uri.https(
                _resourcePublisher,
                '/btech/aktu-$ordinal-year-syllabus',
              ),
            ),
            const SizedBox(height: 9),
            _link(
              title: 'AKTU syllabus portal',
              subtitle: 'Official course and academic session listings',
              url: Uri.https('aktu.ac.in', '/syllabus.html'),
            ),
          ],
        ),
      );
    }

    final kind = widget.type == MaterialType.papers ? 'pyqs' : widget.type.name;
    final yearPath =
        '/aktu-$kind/${year == 1 && kind == 'pyqs' ? '' : 'aktu-'}$ordinal-year-$kind';
    return Scaffold(
      appBar: AppBar(title: const Text('Library')),
      body: FutureBuilder<String>(
        future: _index,
        builder: (context, snapshot) {
          final index = snapshot.hasData
              ? object(jsonDecode(snapshot.data!))
              : <String, dynamic>{};
          final group = object(object(index[kind])['$year']);
          final branch = object(object(group['branches'])[widget.branch]);
          final collectionPath = branch['path'] as String? ?? yearPath;
          final subjects = object(branch['subjects']);
          return StudyBody(
            children: [
              Section(widget.type.title, subtitle: subtitle),
              const SizedBox(height: 17),
              _link(
                title: branch.isEmpty || firstYear
                    ? '$ordinal-year collection'
                    : '${widget.branch} $ordinal-year collection',
                subtitle:
                    'Ryzenstudy · Semesters ${year * 2 - 1} and ${year * 2}',
                url: Uri.https(_resourcePublisher, collectionPath),
              ),
              if (snapshot.connectionState == ConnectionState.waiting) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              if (widget.type == MaterialType.quantum) ...[
                const SizedBox(height: 9),
                _link(
                  title: 'Important questions by subject',
                  subtitle: 'Practice questions compiled from AKTU papers',
                  url: Uri.https(
                    _resourcePublisher,
                    '/aktu-important-questions',
                  ),
                ),
              ],
              if (subjects.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  'Subjects',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 9),
                for (final subject in subjects.entries) ...[
                  if (firstYear && widget.type == MaterialType.papers)
                    Tile(
                      icon: widget.type.icon,
                      title: _paperSubjectTitle(subject.value as String),
                      subtitle: 'Browse by exam year',
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => _PaperArchive(
                            subject: _paperSubjectTitle(
                              subject.value as String,
                            ),
                            collectionPath: subject.key,
                          ),
                        ),
                      ),
                    )
                  else
                    _link(
                      title: subject.value as String,
                      subtitle: 'Open on Ryzenstudy',
                      url: Uri.https(_resourcePublisher, subject.key),
                    ),
                  const SizedBox(height: 8),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

const _resourcePublisher = 'ryzenstudy.com';

String _paperSubjectTitle(String label) => label.endsWith(' Question Papers')
    ? label.substring(0, label.length - ' Question Papers'.length)
    : label;

class _PaperArchive extends StatefulWidget {
  const _PaperArchive({required this.subject, required this.collectionPath});

  final String subject;
  final String collectionPath;

  @override
  State<_PaperArchive> createState() => _PaperArchiveState();
}

class _PaperArchiveState extends State<_PaperArchive> {
  late final Future<List<Json>> _papers = rootBundle
      .loadString('assets/first-year-paper-issues.json')
      .then(
        (contents) => rows(object(jsonDecode(contents))[widget.collectionPath]),
      );
  int? _semester;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Paper archive')),
    body: FutureBuilder<List<Json>>(
      future: _papers,
      builder: (context, snapshot) {
        final all = snapshot.data ?? [];
        final semesters =
            all.map((paper) => paper['semester'] as int).toSet().toList()
              ..sort();
        final visible = all.where(
          (paper) => _semester == null || paper['semester'] == _semester,
        );
        return StudyBody(
          children: [
            Section(widget.subject, subtitle: 'First-year AKTU papers'),
            const SizedBox(height: 16),
            if (snapshot.connectionState == ConnectionState.waiting)
              const LinearProgressIndicator(),
            if (semesters.length > 1) ...[
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('All semesters'),
                    selected: _semester == null,
                    onSelected: (_) => setState(() => _semester = null),
                  ),
                  for (final semester in semesters)
                    ChoiceChip(
                      label: Text('Semester $semester'),
                      selected: _semester == semester,
                      onSelected: (_) => setState(() => _semester = semester),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            for (final paper in visible) ...[
              Tile(
                icon: Icons.picture_as_pdf_outlined,
                title: paper['year'] as String,
                subtitle: 'Semester ${paper['semester']} · Ryzenstudy',
                trailing: const Icon(Icons.open_in_new, size: 19),
                onTap: () => openExternal(
                  context,
                  Uri.https(_resourcePublisher, paper['path'] as String),
                ),
              ),
              const SizedBox(height: 8),
            ],
            TextButton.icon(
              onPressed: () => openExternal(
                context,
                Uri.https(_resourcePublisher, widget.collectionPath),
              ),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Open the full publisher collection'),
            ),
          ],
        );
      },
    ),
  );
}
