import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'circular.dart';
import 'circular_reminders.dart';
import 'design.dart';
import 'erp.dart';
import 'library.dart';
import 'semester_alerts.dart';

export 'circular.dart';

final circularFeed = Uri.parse(
  'https://erp.aktu.ac.in/Webpages/Public/Circular/frmCircularForWebsite.aspx',
);

List<Circular> parseCirculars(String source) {
  final document = html.parse(source);
  final found = <String, Circular>{};
  for (final row in document.querySelectorAll('#tbList tr')) {
    final cells = row.querySelectorAll('td');
    if (cells.length < 5) continue;
    final title = cells[2].text.trim();
    final href = cells[4].querySelector('a[href]')?.attributes['href']?.trim();
    if (title.isEmpty || href == null || href.isEmpty || href.startsWith('#')) {
      continue;
    }
    final target = circularFeed.resolve(href);
    if (!const ['http', 'https'].contains(target.scheme) ||
        target.host.isEmpty) {
      continue;
    }
    final url = target.host == circularFeed.host && target.scheme == 'http'
        ? target.replace(scheme: 'https').toString()
        : target.toString();
    found.putIfAbsent(
      url,
      () => Circular(title, cells[1].text.trim(), cells[3].text.trim(), url),
    );
  }
  return found.values.toList();
}

const _samples = [
  Circular(
    'Even semester registration',
    'Academic Section',
    '27 Nov 2026',
    null,
  ),
  Circular(
    'Revised examination schedule',
    'Examination Department',
    '24 Nov 2026',
    null,
  ),
  Circular(
    'Scholarship application window',
    'Student Welfare',
    '20 Nov 2026',
    null,
  ),
];

class CircularsPage extends StatefulWidget {
  const CircularsPage({
    super.key,
    required this.active,
    required this.demo,
    required this.reminders,
  });
  final bool active;
  final bool demo;
  final CircularReminders reminders;
  @override
  State<CircularsPage> createState() => _CircularsPageState();
}

class _CircularsPageState extends State<CircularsPage> {
  final search = TextEditingController();
  Timer? timer;
  WebViewController? renderer;
  List<Circular> circulars = [];
  String? error;
  bool loading = false;
  bool initialized = false;
  int limit = 35;

  @override
  void initState() {
    super.initState();
    if (widget.demo) circulars = _samples;
    if (widget.active && !widget.demo) activateFeed();
  }

  @override
  void didUpdateWidget(covariant CircularsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.demo || oldWidget.active == widget.active) return;
    if (widget.active) {
      activateFeed();
    } else {
      timer?.cancel();
    }
  }

  void activateFeed() {
    if (!initialized) {
      initialized = true;
      load();
    }
    timer?.cancel();
    timer = Timer.periodic(const Duration(minutes: 5), (_) => load());
  }

  Future<File> cache() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/aktu_circulars.json');
  }

  Future<List<Circular>> fromWebView() async {
    final loaded = Completer<void>();
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!loaded.isCompleted) loaded.complete();
          },
        ),
      );
    if (!mounted) return [];
    setState(() => renderer = controller);
    await controller.loadRequest(circularFeed);
    await loaded.future.timeout(const Duration(seconds: 15));
    for (var attempt = 0; attempt < 6 && mounted; attempt++) {
      final result = await controller.runJavaScriptReturningResult(
        "document.getElementById('tbList')?.outerHTML || ''",
      );
      var table = result.toString();
      if (table.startsWith('"')) table = jsonDecode(table) as String;
      final extracted = parseCirculars(table);
      if (extracted.isNotEmpty) return extracted;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    return [];
  }

  Future<void> load() async {
    if (widget.demo || loading || !mounted) return;
    setState(() {
      loading = true;
      error = null;
    });
    File? saved;
    try {
      saved = await cache();
      if (circulars.isEmpty && await saved.exists()) {
        final items = rows(
          jsonDecode(await saved.readAsString()),
        ).map(Circular.fromJson).toList();
        if (mounted) setState(() => circulars = items);
      }
    } catch (_) {
      // Continue to the public feed when local storage is unavailable.
    }
    try {
      var latest = <Circular>[];
      try {
        final response = await http
            .get(
              circularFeed,
              headers: {
                'Cookie': 'AspxAutoDetectCookieSupport=1',
                'Accept': 'text/html',
              },
            )
            .timeout(const Duration(seconds: 45));
        if (response.statusCode == 200) {
          final parsed = await compute(
            parseCircularsInBackground,
            utf8.decode(response.bodyBytes, allowMalformed: true),
          );
          latest = parsed.map(Circular.fromJson).toList();
        }
      } catch (_) {
        // The embedded browser can follow the site's cookie and script flow.
      }
      if (latest.isEmpty && mounted) latest = await fromWebView();
      if (latest.isEmpty) throw const FormatException('Empty circular feed');
      if (mounted) setState(() => circulars = latest);
      if (saved != null) {
        try {
          final staging = File('${saved.path}.pending');
          await staging.writeAsString(
            jsonEncode(latest.map((item) => item.toJson()).toList()),
          );
          await staging.rename(saved.path);
        } catch (_) {
          // Live notices remain available even if the device cannot cache them.
        }
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = circulars.isEmpty
              ? 'Could not load the live AKTU feed. Try again or open the official page.'
              : 'Could not refresh the live feed. Showing saved circulars.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
          renderer = null;
        });
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final terms = search.text.trim().toLowerCase().split(RegExp(r'\s+'));
    final visible = circulars
        .where((circular) {
          final searchable =
              '${circular.title} ${circular.department} ${circular.date}'
                  .toLowerCase();
          return terms.every(searchable.contains);
        })
        .toList(growable: false);
    final frame = renderer;
    return Stack(
      children: [
        if (frame != null)
          Positioned(
            top: 0,
            left: 0,
            width: 1,
            height: 1,
            child: ExcludeSemantics(
              child: IgnorePointer(child: WebViewWidget(controller: frame)),
            ),
          ),
        StudyBody(
          onRefresh: widget.demo ? null : load,
          children: [
            const Section(
              'AKTU circulars',
              subtitle:
                  'Find university notices and open the attached documents.',
            ),
            const SizedBox(height: 16),
            Tile(
              icon: Icons.notifications_none,
              title: 'Circular reminders',
              subtitle: 'Saved deadlines and the notices they came from',
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CircularRemindersPage(
                    reminders: widget.reminders,
                    openDocument: _openDocument,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (Platform.isAndroid) ...[
              Tile(
                icon: Icons.notifications_active_outlined,
                title: 'Semester alerts',
                subtitle: 'Follow new B.Tech notices for your semester',
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SemesterAlertsPage(),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (widget.demo) ...[
              const Pill(
                'Sample circulars',
                icon: Icons.info_outline,
                fill: mint,
                color: moss,
              ),
              const SizedBox(height: 12),
            ],
            Panel(
              padding: const EdgeInsets.all(9),
              child: TextField(
                controller: search,
                onChanged: (_) => setState(() => limit = 35),
                decoration: InputDecoration(
                  hintText: 'Title, department, or date',
                  labelText: 'Search circulars',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            search.clear();
                            setState(() => limit = 35);
                          },
                        ),
                ),
              ),
            ),
            const SizedBox(height: 13),
            if (loading) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 15),
            ],
            if (error != null) ...[
              Notice(
                'Live feed unavailable',
                error!,
                action: 'Retry',
                onAction: load,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => openExternal(context, circularFeed),
                  child: const Text('Open official AKTU page'),
                ),
              ),
            ],
            if (!loading && visible.isEmpty && error == null)
              const Notice(
                'No matching circulars',
                'Try another title, department or date.',
              ),
            if (visible.isNotEmpty) ...[
              Text(
                search.text.trim().isEmpty
                    ? 'Latest notices'
                    : '${visible.length} matching ${visible.length == 1 ? 'notice' : 'notices'}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 9),
            ],
            for (final circular in visible.take(limit)) ...[
              Tile(
                icon: Icons.picture_as_pdf_outlined,
                title: circular.title,
                subtitle: [
                  circular.date,
                  circular.department,
                ].where((part) => part.isNotEmpty).join(' · '),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openDocument(context, circular),
              ),
              const SizedBox(height: 9),
            ],
            if (visible.length > limit)
              OutlinedButton(
                onPressed: () => setState(() => limit += 35),
                child: const Text('Show more circulars'),
              ),
          ],
        ),
      ],
    );
  }

  void _openDocument(BuildContext context, Circular circular) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            CircularDocument(circular: circular, reminders: widget.reminders),
      ),
    );
  }
}

List<Json> parseCircularsInBackground(String source) =>
    parseCirculars(source).map((circular) => circular.toJson()).toList();

class CircularDocument extends StatefulWidget {
  const CircularDocument({super.key, required this.circular, this.reminders});
  final Circular circular;
  final CircularReminders? reminders;
  @override
  State<CircularDocument> createState() => _CircularDocumentState();
}

class _CircularDocumentState extends State<CircularDocument> {
  static const native = MethodChannel('app.campusdesk/documents');
  late Future<int> document;
  File? local;
  String? get url => widget.circular.url;
  int page = 0;
  late Future<Uint8List?> image;

  @override
  void initState() {
    super.initState();
    document = download();
  }

  Future<int> download() async {
    final dir = await getApplicationSupportDirectory();
    final storage = Directory('${dir.path}/circulars');
    await storage.create(recursive: true);
    final remote = url;
    final key = remote == null
        ? 'campusdesk-demo'
        : sha256.convert(utf8.encode(remote)).toString();
    final file = File('${storage.path}/$key.pdf');
    if (!await file.exists()) {
      final List<int> bytes;
      if (remote == null) {
        final demo = await rootBundle.load('assets/sample-notice.pdf');
        bytes = demo.buffer.asUint8List(demo.offsetInBytes, demo.lengthInBytes);
      } else {
        final response = await http
            .get(Uri.parse(remote))
            .timeout(const Duration(seconds: 25));
        if (response.statusCode != 200) {
          throw const FormatException('Unavailable document');
        }
        bytes = response.bodyBytes;
      }
      if (bytes.length < 5 ||
          ascii.decode(bytes.take(5).toList(), allowInvalid: true) != '%PDF-') {
        throw const FormatException('Unsupported document format');
      }
      final pending = File('${file.path}.pending');
      await pending.writeAsBytes(bytes, flush: true);
      await pending.rename(file.path);
    }
    local = file;
    final pages = await native.invokeMethod<int>('pages', {'path': file.path});
    if (pages == null || pages < 1) {
      throw const FormatException('Empty document');
    }
    image = getPage(0);
    return pages;
  }

  Future<Uint8List?> getPage(int index) => native.invokeMethod<Uint8List>(
    'render',
    {'path': local!.path, 'page': index},
  );

  void goTo(int index) {
    setState(() {
      page = index;
      image = getPage(index);
    });
  }

  Future<void> share() async {
    try {
      await native.invokeMethod<void>('share', {
        'title': widget.circular.title,
        if (local != null) 'path': local!.path,
        if (url != null) 'url': url,
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not share this document.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Circular document'),
      actions: [
        if (widget.reminders != null)
          IconButton(
            tooltip: 'Set reminder',
            icon: const Icon(Icons.notification_add_outlined),
            onPressed: () => editCircularReminder(
              context,
              widget.reminders!,
              widget.circular,
            ),
          ),
      ],
    ),
    body: FutureBuilder<int>(
      future: document,
      builder: (context, snapshot) {
        final pages = snapshot.data;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 14, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.circular.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (url != null)
                    IconButton(
                      tooltip: 'Open source link',
                      icon: const Icon(Icons.open_in_new),
                      onPressed: () => openExternal(context, Uri.parse(url!)),
                    ),
                  if (url != null || pages != null)
                    IconButton(
                      tooltip: 'Share circular',
                      icon: const Icon(Icons.share_outlined),
                      onPressed: share,
                    ),
                ],
              ),
            ),
            Expanded(
              child: snapshot.hasError
                  ? StudyBody(
                      children: [
                        Notice(
                          'Preview unavailable',
                          'The PDF preview could not be loaded.',
                          action: 'Retry',
                          onAction: () => setState(() {
                            page = 0;
                            document = download();
                          }),
                        ),
                      ],
                    )
                  : pages == null
                  ? const Center(child: CircularProgressIndicator())
                  : FutureBuilder<Uint8List?>(
                      future: image,
                      builder: (context, result) {
                        if (result.connectionState == ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (result.data == null) {
                          return const Center(
                            child: Text('This page could not be rendered.'),
                          );
                        }
                        return InteractiveViewer(
                          minScale: .8,
                          maxScale: 5,
                          child: Center(
                            child: Image.memory(
                              result.data!,
                              fit: BoxFit.contain,
                              semanticLabel: 'PDF page ${page + 1}',
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (pages != null)
              SafeArea(
                top: false,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Previous page',
                      onPressed: page > 0 ? () => goTo(page - 1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Text('Page ${page + 1} of $pages'),
                    ),
                    IconButton(
                      tooltip: 'Next page',
                      onPressed: page + 1 < pages ? () => goTo(page + 1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}
