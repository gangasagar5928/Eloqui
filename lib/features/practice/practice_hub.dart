import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../app/theme.dart';
import '../../core/database/db_helper.dart';
import '../../core/widgets/glass.dart';

class PracticeHub extends StatefulWidget {
  const PracticeHub({super.key});

  @override
  State<PracticeHub> createState() => _PracticeHubState();
}

enum _HubCategory { all, exams, skills, daily }

class _PracticeModule {
  final String title;
  final String description;
  final String route;
  final String icon;
  final LinearGradient gradient;
  final String duration;
  final String level;
  final _HubCategory category;
  final String badge;

  const _PracticeModule({
    required this.title,
    required this.description,
    required this.route,
    required this.icon,
    required this.gradient,
    required this.duration,
    required this.level,
    required this.category,
    required this.badge,
  });
}

class _PracticeHubState extends State<PracticeHub> {
  _HubCategory _selectedCategory = _HubCategory.all;
  int _completedSessions = 0;
  int _streakDays = 0;

  static const _modules = <_PracticeModule>[
    // Exams
    _PracticeModule(
      title: 'IELTS Speaking Simulator',
      description: 'Complete 3-part official test simulation with real-time band evaluation.',
      route: '/ielts',
      icon: '🎓',
      gradient: AppColors.gradientIELTS,
      duration: '11–14 min',
      level: 'Band 4.0–9.0',
      category: _HubCategory.exams,
      badge: 'Official Rubric',
    ),
    _PracticeModule(
      title: 'TOEFL iBT Speaking Lab',
      description: 'Integrated campus & academic tasks with strict 45/60s response timers.',
      route: '/toefl',
      icon: '📘',
      gradient: AppColors.gradientPrimary,
      duration: '5–10 min',
      level: '0–30 Score',
      category: _HubCategory.exams,
      badge: 'Timed Prep',
    ),
    _PracticeModule(
      title: 'PTE Academic Speaking',
      description: 'Read Aloud, Repeat Sentence, and Describe Image automated scoring.',
      route: '/pte',
      icon: '📙',
      gradient: AppColors.gradientSecondary,
      duration: '5–8 min',
      level: '10–90 Score',
      category: _HubCategory.exams,
      badge: 'AI Scoring',
    ),
    _PracticeModule(
      title: 'Duolingo English Test (DET)',
      description: 'Picture description & rapid spontaneous speaking on unpredictable prompts.',
      route: '/det',
      icon: '🦉',
      gradient: AppColors.gradientWarm,
      duration: '3–6 min',
      level: '10–160 Scale',
      category: _HubCategory.exams,
      badge: 'Adaptive',
    ),

    // Core Skills
    _PracticeModule(
      title: 'Pronunciation & Phonemes',
      description: 'Targeted phoneme drills, accent reduction, and syllable stress coaching.',
      route: '/pronunciation',
      icon: '🗣️',
      gradient: AppColors.gradientSecondary,
      duration: '5 min',
      level: 'Beginner–Advanced',
      category: _HubCategory.skills,
      badge: 'Phonetic Feedback',
    ),
    _PracticeModule(
      title: 'Grammar & Inversion Workshop',
      description: 'Spoken grammar analysis, article fixes, and negative inversion mastery.',
      route: '/grammar',
      icon: '✍️',
      gradient: AppColors.gradientWarm,
      duration: '5–10 min',
      level: 'B1–C2',
      category: _HubCategory.skills,
      badge: 'Real-Time Fixes',
    ),
    _PracticeModule(
      title: 'Vocabulary & Collocations',
      description: 'Master high-frequency academic vocabulary and C1/C2 collocations.',
      route: '/vocabulary',
      icon: '📚',
      gradient: AppColors.gradientPrimary,
      duration: '8 min',
      level: 'Intermediate–C2',
      category: _HubCategory.skills,
      badge: 'Active Recall',
    ),

    // Daily & Conversational
    _PracticeModule(
      title: 'Daily AI Conversation',
      description: 'Spontaneous open chat with personalized conversational AI coach.',
      route: '/conversation',
      icon: '💬',
      gradient: AppColors.gradientPrimary,
      duration: 'Flexible',
      level: 'All Levels',
      category: _HubCategory.daily,
      badge: 'Natural Chat',
    ),
    _PracticeModule(
      title: 'Daily Adaptive Goal',
      description: 'Custom daily speaking targets, streak challenges, and adaptive routines.',
      route: '/daily',
      icon: '📅',
      gradient: AppColors.gradientWarm,
      duration: '15 min/day',
      level: 'Personalized',
      category: _HubCategory.daily,
      badge: 'Habit Builder',
    ),
    _PracticeModule(
      title: 'Offline Lesson Library',
      description: 'Curated audio lessons, downloadable dialogues, and topic prompt packs.',
      route: '/library',
      icon: '📖',
      gradient: AppColors.gradientSecondary,
      duration: 'Self-Paced',
      level: 'A1–C2',
      category: _HubCategory.daily,
      badge: '100% Offline',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    try {
      final logs = await DbHelper.instance.getDailyLogs(days: 30);
      final total = logs.fold<int>(0, (sum, l) => sum + ((l['sessions_count'] ?? 0) as int));
      if (mounted) {
        setState(() {
          _completedSessions = total;
          _streakDays = logs.length;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _modules.where((m) {
      if (_selectedCategory == _HubCategory.all) return true;
      return m.category == _selectedCategory;
    }).toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Interactive Practice Hub'),
        actions: [
          IconButton(
            icon: const Icon(Icons.bar_chart_outlined),
            onPressed: () => context.go('/analytics'),
            tooltip: 'View Progress',
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Daily Challenge Banner
            _DailyChallengeCard(
              onStart: () => context.go('/conversation'),
            ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.1, end: 0),
            const SizedBox(height: 16),

            // Stats bar
            Row(
              children: [
                Expanded(
                  child: _StatMiniChip(
                    emoji: '🔥',
                    title: 'Practice Streak',
                    value: '$_streakDays Days',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _StatMiniChip(
                    emoji: '🎯',
                    title: 'Drills Completed',
                    value: '$_completedSessions Sessions',
                  ),
                ),
              ],
            ).animate(delay: 100.ms).fadeIn(),
            const SizedBox(height: 20),

            // Category Filter Pills
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _FilterPill(
                    label: 'All Drills',
                    selected: _selectedCategory == _HubCategory.all,
                    onTap: () => setState(() => _selectedCategory = _HubCategory.all),
                  ),
                  const SizedBox(width: 8),
                  _FilterPill(
                    label: '🎓 Official Exams',
                    selected: _selectedCategory == _HubCategory.exams,
                    onTap: () => setState(() => _selectedCategory = _HubCategory.exams),
                  ),
                  const SizedBox(width: 8),
                  _FilterPill(
                    label: '⚡ Core Skills',
                    selected: _selectedCategory == _HubCategory.skills,
                    onTap: () => setState(() => _selectedCategory = _HubCategory.skills),
                  ),
                  const SizedBox(width: 8),
                  _FilterPill(
                    label: '📅 Daily Practice',
                    selected: _selectedCategory == _HubCategory.daily,
                    onTap: () => setState(() => _selectedCategory = _HubCategory.daily),
                  ),
                ],
              ),
            ).animate(delay: 150.ms).fadeIn(),
            const SizedBox(height: 16),

            // Modules List
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, i) {
                final m = filtered[i];
                return _PracticeCard(
                  module: m,
                  onTap: () => context.go(m.route),
                ).animate(delay: (50 * i).ms).fadeIn(duration: 350.ms).slideX(begin: 0.05, end: 0);
              },
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class _DailyChallengeCard extends StatelessWidget {
  final VoidCallback onStart;
  const _DailyChallengeCard({required this.onStart});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.gradientPrimary,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.35),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  '⚡ TODAY\'S SPEAKING DRILL',
                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                ),
              ),
              const Spacer(),
              const Text('10 Min', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Should Artificial Intelligence replace standard classroom exams?',
            style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800, height: 1.3),
          ),
          const SizedBox(height: 6),
          Text(
            'State your position, present two contrasting arguments, and conclude with an illustrative example.',
            style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: onStart,
              icon: const Icon(Icons.mic, color: AppColors.primary, size: 18),
              label: const Text('Start AI Practice Session →', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatMiniChip extends StatelessWidget {
  final String emoji;
  final String title;
  final String value;
  const _StatMiniChip({required this.emoji, required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.darkCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.darkBorder),
      ),
      child: Row(
        children: [
          Text(emoji, style: const TextStyle(fontSize: 22)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                const SizedBox(height: 2),
                Text(value, style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w800, fontSize: 14)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _FilterPill({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.darkCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? AppColors.primary : AppColors.darkBorder),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : AppColors.textSecondary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

class _PracticeCard extends StatelessWidget {
  final _PracticeModule module;
  final VoidCallback onTap;
  const _PracticeCard({required this.module, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.darkCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.darkBorder),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: module.gradient,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(module.icon, style: const TextStyle(fontSize: 24)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              module.title,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              module.badge,
                              style: const TextStyle(color: AppColors.secondary, fontSize: 10, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        module.description,
                        style: const TextStyle(color: AppColors.textSecondary, fontSize: 12, height: 1.4),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(Icons.timer_outlined, size: 14, color: AppColors.textMuted),
                          const SizedBox(width: 4),
                          Text(module.duration, style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                          const SizedBox(width: 12),
                          Icon(Icons.auto_graph_outlined, size: 14, color: AppColors.textMuted),
                          const SizedBox(width: 4),
                          Text(module.level, style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                          const Spacer(),
                          const Text(
                            'Practice →',
                            style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, fontSize: 12),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
