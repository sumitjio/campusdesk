import 'package:flutter/material.dart';

import 'design.dart';
import 'erp.dart';
import 'library.dart';

class PlusPage extends StatelessWidget {
  const PlusPage({
    super.key,
    required this.demo,
    required this.version,
    required this.onMarks,
    required this.onLibrary,
    required this.onAbout,
    required this.onExit,
  });

  final bool demo;
  final String version;
  final VoidCallback onMarks;
  final VoidCallback onLibrary;
  final VoidCallback onAbout;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const forward = Icon(Icons.chevron_right);

    return StudyBody(
      children: [
        const Section('Plus'),
        const SizedBox(height: 17),
        Text('Academic services', style: theme.textTheme.titleMedium),
        const SizedBox(height: 10),
        ActionGrid(
          children: [
            ActionCard(
              icon: Icons.leaderboard_outlined,
              title: 'Internal marks',
              subtitle: 'Exam totals and subject scores',
              onTap: onMarks,
            ),
            ActionCard(
              icon: Icons.auto_stories_outlined,
              title: 'Study Material & Quantums',
              subtitle: 'Notes, papers and guides',
              onTap: onLibrary,
            ),
            ActionCard(
              icon: Icons.workspace_premium_outlined,
              title: 'AKTU Result',
              subtitle: 'University One View',
              external: true,
              onTap: () => openExternal(
                context,
                Uri.https('erp.aktu.ac.in', '/WebPages/OneView/OneView.aspx'),
              ),
            ),
            ActionCard(
              icon: Icons.rate_review_outlined,
              title: 'Faculty Feedback',
              subtitle: 'AKGEC feedback form',
              external: true,
              onTap: () => openExternal(
                context,
                Uri.parse(
                  '${Erp.portalUrl}/studentFeedback/custom_faculty_feedBack',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Text('Support and account', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 10),
        Tile(
          icon: Icons.info_outline,
          title: 'Contact & About',
          subtitle: 'College contact and app information',
          trailing: forward,
          onTap: onAbout,
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: theme.colorScheme.error,
          ),
          onPressed: onExit,
          icon: const Icon(Icons.logout),
          label: Text(demo ? 'Leave demo' : 'Sign out'),
        ),
        const SizedBox(height: 14),
        Text(
          'CampusDesk · v$version',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
