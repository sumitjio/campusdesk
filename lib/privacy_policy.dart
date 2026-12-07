import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design.dart';
import 'library.dart' show openExternal;

class PrivacyPolicyPage extends StatefulWidget {
  const PrivacyPolicyPage({super.key});

  static final online = Uri.https(
    'github.com',
    '/sumitjio/campusdesk/blob/main/PRIVACY.md',
  );

  static void open(BuildContext context) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const PrivacyPolicyPage()));
  }

  @override
  State<PrivacyPolicyPage> createState() => _PrivacyPolicyPageState();
}

class _PrivacyPolicyPageState extends State<PrivacyPolicyPage> {
  late final Future<String> _policy = rootBundle.loadString('PRIVACY.md');

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Privacy policy')),
    body: FutureBuilder<String>(
      future: _policy,
      builder: (context, snapshot) {
        final policy = snapshot.data;
        final theme = Theme.of(context);
        return StudyBody(
          children: [
            if (snapshot.hasError)
              const Notice(
                'Privacy policy unavailable',
                'Read the online copy.',
              )
            else if (policy == null)
              const LinearProgressIndicator()
            else
              for (final block in policy.trim().split(RegExp(r'\r?\n\s*\r?\n')))
                if (!block.startsWith('# ')) ...[
                  Text(
                    block.startsWith('## ') ? block.substring(3) : block,
                    style: block.startsWith('## ')
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                ],
            TextButton.icon(
              onPressed: () => openExternal(context, PrivacyPolicyPage.online),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Read online'),
            ),
          ],
        );
      },
    ),
  );
}
