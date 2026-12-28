import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/design_tokens.dart';
import '../../core/theme/mizan_fonts.dart';
import '../../core/theme/theme_extensions.dart';

class AdminHomeScreen extends StatelessWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Admin studio',
          style: TextStyle(
            color: colors.textPrimary,
            fontFamily: MizanFonts.serif,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
        children: [
          Text(
            'Care for the library',
            style: TextStyle(
              color: colors.textPrimary,
              fontFamily: MizanFonts.serif,
              fontSize: 26,
              height: 1.15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Upload and publish books, tend campaigns, and keep the app honest and calm.',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 22),
          _AdminGroup(
            label: 'Library',
            children: [
              _AdminTile(
                icon: Icons.auto_stories_rounded,
                title: 'Books',
                subtitle:
                    'Add books, upload PDF, EPUB or page images, preview and publish',
                onTap: () => context.push('/admin/books'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _AdminGroup(
            label: 'Giving',
            children: [
              _AdminTile(
                icon: Icons.volunteer_activism_outlined,
                title: 'Donations',
                subtitle: 'Manage personal cases and verified campaigns',
                onTap: () => context.push('/admin/charities'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _AdminGroup(
            label: 'Insights & announcements',
            children: [
              _AdminTile(
                icon: Icons.fact_check_outlined,
                title: 'Evidence',
                subtitle: 'Review and maintain act evidence entries',
                onTap: () => context.push('/admin/evidence'),
              ),
              const SizedBox(height: 10),
              _AdminTile(
                icon: Icons.insights_outlined,
                title: 'Analytics',
                subtitle: 'View admin metrics and live summaries',
                onTap: () => context.push('/admin/analytics'),
              ),
              const SizedBox(height: 10),
              _AdminTile(
                icon: Icons.campaign_outlined,
                title: 'Broadcasts',
                subtitle: 'Create announcements and measure engagement',
                onTap: () => context.push('/admin/broadcasts'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AdminGroup extends StatelessWidget {
  const _AdminGroup({required this.label, required this.children});

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 9),
          child: Text(
            label.toUpperCase(),
            style: TextStyle(
              color: colors.primary,
              fontSize: 10.5,
              letterSpacing: 1.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        ...children,
      ],
    );
  }
}

class _AdminTile extends StatelessWidget {
  const _AdminTile({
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
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.surfaceElevated,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.borderSubtle),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: colors.primary, size: 22),
              ),
              const SizedBox(width: MizanSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontFamily: MizanFonts.serif,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12.5,
                        height: 1.38,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, color: colors.iconSecondary),
            ],
          ),
        ),
      ),
    );
  }
}
