import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'attendance_page.dart';
import 'circular_reminders.dart';
import 'circulars.dart';
import 'design.dart';
import 'device_list.dart';
import 'erp.dart';
import 'internal_marks_page.dart';
import 'library.dart';
import 'plus_page.dart';
import 'privacy_policy.dart';
import 'semester_alerts.dart';
import 'timetable.dart';

const _appVersion = '1.0.14';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CampusDesk());
}

class CampusDesk extends StatefulWidget {
  const CampusDesk({super.key});

  @override
  State<CampusDesk> createState() => _CampusDeskState();
}

class _CampusDeskState extends State<CampusDesk> {
  static const _themeKey = 'campus_desk_theme';
  static const _storage = FlutterSecureStorage();
  ThemeMode _mode = ThemeMode.system;
  final _reminders = CircularReminders();
  final _navigator = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _restoreTheme();
    CircularReminders.channel.setMethodCallHandler((call) async {
      if (call.method == 'opened') await _openReminderDocument();
      if (call.method == 'semesterOpened') await _openSemesterDocument();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _openReminderDocument();
      await _openSemesterDocument();
    });
  }

  Future<void> _openSemesterDocument() async {
    if (!mounted || _navigator.currentState == null) return;
    final circular = await takeSemesterCircular();
    if (circular == null || !mounted) return;
    _navigator.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) =>
            CircularDocument(circular: circular, reminders: _reminders),
      ),
    );
  }

  Future<void> _openReminderDocument() async {
    if (!mounted || _navigator.currentState == null) return;
    final id = await _reminders.takeOpened();
    if (id == null) return;
    await _reminders.ready;
    if (!mounted) return;
    for (final reminder in _reminders.items.where((item) => item.id == id)) {
      _navigator.currentState?.push(
        MaterialPageRoute<void>(
          builder: (_) => CircularDocument(
            circular: reminder.circular,
            reminders: _reminders,
          ),
        ),
      );
      break;
    }
  }

  @override
  void dispose() {
    CircularReminders.channel.setMethodCallHandler(null);
    _reminders.dispose();
    super.dispose();
  }

  Future<void> _restoreTheme() async {
    try {
      final saved = await _storage.read(key: _themeKey);
      if (!mounted || _mode != ThemeMode.system || saved == null) return;
      setState(
        () => _mode = saved == 'dark' ? ThemeMode.dark : ThemeMode.light,
      );
    } on Exception {
      // Use the system appearance when the preference cannot be read.
    }
  }

  Future<void> _changeTheme(bool dark) async {
    try {
      await _storage.write(key: _themeKey, value: dark ? 'dark' : 'light');
    } on Exception {
      // The theme can still be changed for the current session.
    }
    if (mounted) {
      setState(() => _mode = dark ? ThemeMode.dark : ThemeMode.light);
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CampusDesk',
    debugShowCheckedModeBanner: false,
    theme: campusTheme(),
    darkTheme: campusTheme(brightness: Brightness.dark),
    themeMode: _mode,
    navigatorKey: _navigator,
    home: Entry(onThemeChanged: _changeTheme, reminders: _reminders),
  );
}

class Entry extends StatefulWidget {
  const Entry({
    super.key,
    required this.onThemeChanged,
    required this.reminders,
  });
  final ValueChanged<bool> onThemeChanged;
  final CircularReminders reminders;
  @override
  State<Entry> createState() => _EntryState();
}

class _EntryState extends State<Entry> {
  final erp = Erp();
  bool starting = true;
  bool demo = false;

  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    try {
      await erp.restore();
    } catch (_) {
      /* A cached profile can still be used while the ERP is offline. */
    }
    if (mounted) setState(() => starting = false);
  }

  @override
  Widget build(BuildContext context) {
    if (starting) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Mark(size: 62),
              SizedBox(height: 23),
              CircularProgressIndicator(strokeWidth: 2),
            ],
          ),
        ),
      );
    }
    if (demo || erp.isSignedIn) {
      return Desk(
        erp: erp,
        demo: demo,
        reminders: widget.reminders,
        onThemeChanged: widget.onThemeChanged,
        onExit: () async {
          if (!demo) await erp.signOut();
          if (mounted) setState(() => demo = false);
        },
      );
    }
    return SignIn(
      erp: erp,
      onSignIn: () => setState(() {}),
      onDemo: () => setState(() => demo = true),
    );
  }
}

class SignIn extends StatefulWidget {
  const SignIn({
    super.key,
    required this.erp,
    required this.onSignIn,
    required this.onDemo,
  });
  final Erp erp;
  final VoidCallback onSignIn;
  final VoidCallback onDemo;
  @override
  State<SignIn> createState() => _SignInState();
}

class _SignInState extends State<SignIn> {
  final form = GlobalKey<FormState>();
  final username = TextEditingController();
  final password = TextEditingController();
  bool remember = true;
  bool hidden = true;
  bool progress = false;
  String? error;

  @override
  void dispose() {
    username.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (progress || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      progress = true;
      error = null;
      hidden = true;
    });
    try {
      await widget.erp.signIn(
        username.text.trim(),
        password.text,
        remember: remember,
      );
      if (mounted) widget.onSignIn();
    } on ErpAuthenticatorRequired {
      password.clear();
      if (!mounted) return;
      final verified = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => VerificationPage(erp: widget.erp)),
      );
      widget.erp.cancelVerification();
      if (mounted && verified == true) widget.onSignIn();
    } on ErpError catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Could not reach the AKGEC ERP. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => progress = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: StudyBody(
        maxWidth: 510,
        children: [
          const SizedBox(height: 12),
          const Row(
            children: [
              Mark(),
              SizedBox(width: 10),
              Text(
                'CampusDesk',
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.6,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const DeskHero(
            title: 'Your campus.\nOne place.',
            subtitle: 'Live attendance, study materials, and AKTU circulars.',
          ),
          const SizedBox(height: 16),
          Panel(
            child: AutofillGroup(
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'ERP sign-in',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Use your AKGEC student account.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: username,
                      autofillHints: const [AutofillHints.username],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'ERP username',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'Enter your ERP username.'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: password,
                      obscureText: hidden,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) => submit(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          tooltip: hidden ? 'Show password' : 'Hide password',
                          onPressed: () => setState(() => hidden = !hidden),
                          icon: Icon(
                            hidden
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (value) => value == null || value.isEmpty
                          ? 'Enter your ERP password.'
                          : null,
                    ),
                    CheckboxListTile(
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      value: remember,
                      dense: true,
                      title: const Text('Keep me signed in'),
                      onChanged: progress
                          ? null
                          : (value) =>
                                setState(() => remember = value ?? false),
                    ),
                    Text(
                      'Your sign-in details go to AKGEC ERP over HTTPS. '
                      'Keep me signed in stores an encrypted session and profile on this device.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    TextButton(
                      onPressed: () => PrivacyPolicyPage.open(context),
                      child: const Text('Privacy policy'),
                    ),
                    if (error != null) ...[
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () =>
                              openExternal(context, Uri.parse(Erp.portalUrl)),
                          child: const Text('Open official ERP'),
                        ),
                      ),
                    ],
                    FilledButton(
                      onPressed: progress ? null : submit,
                      child: progress
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Sign in'),
                    ),
                    TextButton(
                      onPressed: progress ? null : widget.onDemo,
                      child: const Text('Explore demo workspace'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class VerificationPage extends StatefulWidget {
  const VerificationPage({super.key, required this.erp});
  final Erp erp;

  @override
  State<VerificationPage> createState() => _VerificationPageState();
}

class _VerificationPageState extends State<VerificationPage> {
  final form = GlobalKey<FormState>();
  final input = TextEditingController();
  bool submitting = false;
  String? error;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (submitting || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      await widget.erp.verifyAuthenticator(input.text.trim());
      if (mounted && widget.erp.isSignedIn) Navigator.of(context).pop(true);
    } on ErpError catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Could not reach the ERP verification service. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !submitting,
    child: Scaffold(
      appBar: AppBar(title: const Text('ERP verification')),
      body: StudyBody(
        maxWidth: 510,
        children: [
          const Section(
            'Verify your sign-in',
            subtitle: 'Enter the six-digit code from your authenticator app.',
          ),
          const SizedBox(height: 18),
          Form(
            key: form,
            child: TextFormField(
              controller: input,
              enabled: !submitting && widget.erp.awaitingVerification,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              textInputAction: TextInputAction.done,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Authenticator code',
                prefixIcon: Icon(Icons.lock_outline),
              ),
              validator: (value) =>
                  RegExp(r'^\d{6}$').hasMatch(value?.trim() ?? '')
                  ? null
                  : 'Enter a six-digit code.',
              onFieldSubmitted: (_) => submit(),
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 16),
          if (widget.erp.awaitingVerification)
            FilledButton(
              onPressed: submitting ? null : submit,
              child: Text(submitting ? 'Verifying…' : 'Verify and sign in'),
            )
          else if (!submitting)
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Back to sign-in'),
            ),
          TextButton(
            onPressed: submitting
                ? null
                : () => openExternal(context, Uri.parse(Erp.portalUrl)),
            child: const Text('Open official ERP'),
          ),
        ],
      ),
    ),
  );
}

class Desk extends StatefulWidget {
  const Desk({
    super.key,
    required this.erp,
    required this.demo,
    required this.reminders,
    required this.onExit,
    required this.onThemeChanged,
  });
  final Erp erp;
  final bool demo;
  final CircularReminders reminders;
  final Future<void> Function() onExit;
  final ValueChanged<bool> onThemeChanged;
  @override
  State<Desk> createState() => _DeskState();
}

enum _DeskTab { attendance, plus, library, circulars, overview }

class _DeskState extends State<Desk> {
  _DeskTab tab = _DeskTab.attendance;
  late final AttendanceState attendance;
  late final DeviceList<ScheduledClass> timetable;
  @override
  void initState() {
    super.initState();
    attendance = AttendanceState(widget.erp, demo: widget.demo);
    timetable = openTimetable(
      widget.demo ? 'demo' : widget.erp.accountId.toString(),
    );
    attendance.refresh();
  }

  @override
  void dispose() {
    attendance.dispose();
    timetable.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final student = widget.erp.student;
    final name = widget.demo ? 'Aarav' : student?.firstName ?? 'Student';
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Mark(size: 34),
            SizedBox(width: 9),
            Flexible(
              child: Text(
                'CampusDesk',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          if (widget.demo) const Pill('Demo'),
          IconButton.filledTonal(
            tooltip: dark ? 'Switch to light theme' : 'Switch to dark theme',
            icon: Icon(
              dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
            onPressed: () => widget.onThemeChanged(!dark),
          ),
          IconButton(
            tooltip: 'Profile',
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ProfilePage(
                    erp: widget.erp,
                    demo: widget.demo,
                    onExit: widget.onExit,
                  ),
                ),
              );
              if (mounted) setState(() {});
            },
            icon: CircleAvatar(
              radius: 16,
              backgroundColor: deep,
              child: Text(
                name.characters.first.toUpperCase(),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: IndexedStack(
          index: tab.index,
          children: [
            AttendancePage(
              state: attendance,
              timetable: timetable,
              onSignInAgain: widget.onExit,
            ),
            PlusPage(
              demo: widget.demo,
              version: _appVersion,
              onMarks: () => InternalMarksPage.open(
                context,
                widget.erp,
                demo: widget.demo,
                onSignInAgain: widget.onExit,
              ),
              onLibrary: () => setState(() => tab = _DeskTab.library),
              onAbout: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const AboutPage())),
              onExit: () => _confirmExit(context, widget.demo, widget.onExit),
            ),
            const LibraryPage(),
            CircularsPage(
              active: tab == _DeskTab.circulars,
              demo: widget.demo,
              reminders: widget.reminders,
            ),
            _Overview(
              name: name,
              attendance: attendance,
              onSelect: (destination) => setState(() => tab = destination),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Material(
          elevation: 4,
          shadowColor: deep.withValues(alpha: .20),
          color: Theme.of(context).colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(25),
            side: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: NavigationBar(
            selectedIndex: tab.index,
            onDestinationSelected: (i) =>
                setState(() => tab = _DeskTab.values[i]),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.donut_large_outlined),
                selectedIcon: Icon(Icons.donut_large),
                label: 'Attendance',
              ),
              NavigationDestination(
                icon: Icon(Icons.add_circle_outline),
                selectedIcon: Icon(Icons.add_circle),
                label: 'Plus',
              ),
              NavigationDestination(
                icon: Icon(Icons.auto_stories_outlined),
                selectedIcon: Icon(Icons.auto_stories),
                label: 'Library',
              ),
              NavigationDestination(
                icon: Icon(Icons.campaign_outlined),
                selectedIcon: Icon(Icons.campaign),
                label: 'Circulars',
              ),
              NavigationDestination(
                icon: Icon(Icons.space_dashboard_outlined),
                selectedIcon: Icon(Icons.space_dashboard_rounded),
                label: 'Overview',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DeskHero extends StatelessWidget {
  const DeskHero({super.key, required this.title, required this.subtitle});
  final String title;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Spotlight(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.headlineLarge?.copyWith(color: heroText),
        ),
        const SizedBox(height: 10),
        Text(
          subtitle,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: heroMuted),
        ),
      ],
    ),
  );
}

class _Overview extends StatelessWidget {
  const _Overview({
    required this.name,
    required this.attendance,
    required this.onSelect,
  });
  final String name;
  final AttendanceState attendance;
  final ValueChanged<_DeskTab> onSelect;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: attendance,
    builder: (context, _) {
      final current = attendance.data?.overall;
      return StudyBody(
        onRefresh: attendance.refresh,
        children: [
          DeskHero(
            title: 'Hi, $name.',
            subtitle: 'Your study materials and\ncampus updates, together.',
          ),
          const SizedBox(height: 24),
          Text('Your tools', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 11),
          LayoutBuilder(
            builder: (context, box) {
              final library = DashboardCard(
                title: 'Study library',
                subtitle: 'Notes, PYQs & syllabus',
                icon: Icons.auto_stories_outlined,
                color: mist,
                tint: deep,
                onTap: () => onSelect(_DeskTab.library),
              );
              final tracker = DashboardCard(
                title: 'Attendance',
                subtitle: current != null && current.total > 0
                    ? '${current.percent.toStringAsFixed(1)}% overall'
                    : 'Class history & planner',
                icon: Icons.donut_large_rounded,
                color: mint,
                tint: moss,
                onTap: () => onSelect(_DeskTab.attendance),
              );
              if (box.maxWidth < 310) {
                return Column(
                  children: [library, const SizedBox(height: 10), tracker],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: library),
                  const SizedBox(width: 11),
                  Expanded(child: tracker),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          Text(
            'University updates',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 11),
          Tile(
            icon: Icons.campaign_outlined,
            title: 'AKTU circulars',
            subtitle: 'Search and open university notices',
            trailing: const Icon(Icons.chevron_right),
            onTap: () => onSelect(_DeskTab.circulars),
          ),
        ],
      );
    },
  );
}

class DashboardCard extends StatelessWidget {
  const DashboardCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.tint,
    required this.onTap,
  });
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final Color tint;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Panel(
    onTap: onTap,
    color: color,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 39,
            height: 39,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .68),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: tint, size: 22),
          ),
        ),
        const SizedBox(height: 13),
        Text(
          title,
          style: TextStyle(
            color: tint,
            fontSize: 17,
            fontWeight: FontWeight.w800,
            letterSpacing: -.3,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: TextStyle(color: tint, fontSize: 12, height: 1.3),
        ),
      ],
    ),
  );
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.erp,
    required this.demo,
    required this.onExit,
  });
  final Erp erp;
  final bool demo;
  final Future<void> Function() onExit;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool loading = false;
  String? loadError;
  bool get demo => widget.demo;

  Future<void> retryProfile() async {
    setState(() {
      loading = true;
      loadError = null;
    });
    try {
      await widget.erp.refreshProfile();
    } on ErpError catch (error) {
      if (mounted) setState(() => loadError = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => loadError = 'Could not reach the AKGEC ERP. Try again.');
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final student = widget.erp.student;
    final profile =
        student ??
        Student(
          demo
              ? {
                  'firstName': 'Aarav',
                  'lastName': 'Sharma',
                  'courseName': 'B.Tech',
                  'sectionName': 'CSE A',
                  'semester': '3',
                }
              : {},
        );
    const fields = <String, Map<String, List<String>>>{
      'Academic details': {
        'Course': ['courseName', 'selectedCourse'],
        'Admission number': ['admissionNumber'],
        'Roll number': ['rollNumber'],
        'Batch / section': ['sectionName', 'batchName', 'selectedSection'],
        'Semester': ['semester', 'selectedSemester'],
      },
      'Personal details': {
        'Gender': ['gender'],
        'Date of birth': ['dob'],
        'Email': ['email'],
        'Mobile': ['smsMobileNumber'],
      },
      'Parent details': {
        'Father’s name': ['fatherName'],
        'Mother’s name': ['motherName'],
        'Parent mobile': ['parentMobileNumber'],
      },
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: StudyBody(
        children: [
          if (!demo && student == null) ...[
            Notice(
              'Profile unavailable',
              loadError ??
                  'Your ERP session is active. Your profile is temporarily unavailable.',
              action: loading ? null : 'Retry loading profile',
              onAction: retryProfile,
            ),
            if (loading) ...[
              const SizedBox(height: 10),
              const LinearProgressIndicator(),
            ],
            const SizedBox(height: 12),
          ],
          Panel(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 27,
                  backgroundColor: deep,
                  child: Icon(Icons.person_outline, color: Colors.white),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profile.name.isEmpty ? 'Student' : profile.name,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      Text(
                        demo
                            ? 'Sample student profile'
                            : profile.value(['email'], 'AKGEC student'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (demo || student != null)
            for (final group in fields.entries) ...[
              const SizedBox(height: 22),
              Text(group.key, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 9),
              Panel(
                child: Column(
                  children: [
                    for (final entry in group.value.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry.key,
                                style: TextStyle(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                profile
                                    .value(entry.value, '—')
                                    .split(
                                      entry.key == 'Date of birth'
                                          ? 'T'
                                          : '\x00',
                                    )
                                    .first,
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          const SizedBox(height: 16),
          Tile(
            icon: Icons.info_outline,
            title: 'About CampusDesk',
            subtitle: 'App information and credits',
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const AboutPage())),
          ),
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: loading
                ? null
                : () => _confirmExit(context, demo, widget.onExit),
            child: Text(demo ? 'Leave demo' : 'Sign out'),
          ),
        ],
      ),
    );
  }
}

Future<void> _confirmExit(
  BuildContext context,
  bool demo,
  Future<void> Function() onExit,
) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(demo ? 'Leave demo?' : 'Sign out?'),
      content: Text(
        demo
            ? 'Return to ERP sign-in.'
            : 'Your saved session will be removed from this device.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: Text(demo ? 'Leave demo' : 'Sign out'),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return;
  try {
    await onExit();
    if (context.mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not clear the saved session. Try again.'),
        ),
      );
    }
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Contact & About')),
    body: StudyBody(
      children: [
        const Section('CampusDesk', subtitle: 'Version $_appVersion'),
        const SizedBox(height: 18),
        Tile(
          icon: Icons.privacy_tip_outlined,
          title: 'Privacy policy',
          subtitle: 'ERP sign-in and data saved on this device',
          trailing: const Icon(Icons.chevron_right),
          onTap: () => PrivacyPolicyPage.open(context),
        ),
        const SizedBox(height: 10),
        Tile(
          icon: Icons.mail_outline,
          title: 'Contact AKGEC',
          subtitle: 'info@akgec.ac.in',
          onTap: () => openExternal(
            context,
            Uri(scheme: 'mailto', path: 'info@akgec.ac.in'),
          ),
          trailing: const Icon(Icons.open_in_new, size: 19),
        ),
        const SizedBox(height: 18),
        const Tile(
          icon: Icons.auto_stories_outlined,
          title: 'Study library',
          subtitle: 'B.Tech syllabi, past papers and subject listings.',
        ),
        const SizedBox(height: 10),
        const Tile(
          icon: Icons.donut_large_outlined,
          title: 'Attendance',
          subtitle: 'View your AKGEC attendance and plan for the 75% target.',
        ),
        const SizedBox(height: 10),
        const Tile(
          icon: Icons.campaign_outlined,
          title: 'AKTU circulars',
          subtitle:
              'Search university notices and open or share their documents.',
        ),
        const SizedBox(height: 18),
        Text(
          'CampusDesk is an independent student workspace for AKGEC and AKTU resources.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}
