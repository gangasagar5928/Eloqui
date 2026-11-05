import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../app/theme.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  static const _curatedCollections = [
    (
      title: 'Downloadable Packs & Drills',
      subtitle: 'Download full packs for 100% offline access.',
      icon: Icons.cloud_download_outlined,
      route: '/library/downloadable',
      gradient: AppColors.gradientPrimary,
    ),
    (
      title: 'Vocabulary & Idiom Vault',
      subtitle: 'Browse 500+ high-impact CEFR C1/C2 idioms and academic collocations.',
      icon: Icons.library_books_outlined,
      route: '/vocabulary',
      gradient: AppColors.gradientSecondary,
    ),
    (
      title: 'Pronunciation & Accent Drills',
      subtitle: 'Minimal pairs, phoneme guides, and syllable stress patterns.',
      icon: Icons.record_voice_over_outlined,
      route: '/pronunciation',
      gradient: AppColors.gradientWarm,
    ),
    (
      title: 'Grammar Reference & Inversion Rules',
      subtitle: 'Master negative inversions, conditional clauses, and prepositions.',
      icon: Icons.spellcheck_outlined,
      route: '/grammar',
      gradient: AppColors.gradientIELTS,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Offline Learning Library'),
        actions: [
          IconButton(
            icon: const Icon(Icons.download_for_offline_outlined),
            onPressed: () => context.go('/library/downloadable'),
            tooltip: 'Download Packs',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Banner
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: AppColors.gradientPrimary,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('📚 100% Offline Learning Hub', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  'All audio drills, grammar workshops, and vocabulary flashcards run locally on device with zero internet required.',
                  style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: () => context.go('/library/downloadable'),
                  icon: const Icon(Icons.download, size: 16),
                  label: const Text('Manage Downloaded Packs →'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.primary,
                  ),
                ),
              ],
            ),
          ).animate().fadeIn(duration: 400.ms),
          const SizedBox(height: 24),

          Text('Curated Study Collections', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),

          ..._curatedCollections.map((c) => Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: AppColors.darkCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.darkBorder),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: c.gradient,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(c.icon, color: Colors.white, size: 24),
                  ),
                  title: Text(c.title, style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 15)),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(c.subtitle, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12, height: 1.4)),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.textMuted),
                  onTap: () => context.go(c.route),
                ),
              )),
        ],
      ),
    );
  }
}
