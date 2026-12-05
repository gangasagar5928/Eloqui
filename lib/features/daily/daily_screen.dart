import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../app/theme.dart';
import '../../core/database/db_helper.dart';

class DailyScreen extends StatefulWidget {
  const DailyScreen({super.key});

  @override
  State<DailyScreen> createState() => _DailyScreenState();
}

class _DailyScreenState extends State<DailyScreen> {
  int _todaySpeakingSeconds = 0;
  final int _targetMinutes = 15;
  int _streak = 0;

  final List<({String title, String desc, String route, String icon, bool done})> _tasks = [
    (title: 'Spontaneous Speaking Drill', desc: '5 min AI conversation on open topics', route: '/conversation', icon: '💬', done: false),
    (title: 'IELTS / Exam Question Practice', desc: 'Complete 1 Part 1, Part 2 or TOEFL task', route: '/ielts', icon: '🎓', done: false),
    (title: 'Pronunciation & Word Stress', desc: 'Practice 5 challenging phonetic words', route: '/pronunciation', icon: '🗣️', done: false),
    (title: 'Grammar & Inversion Review', desc: 'Fix subject-verb and inversion drills', route: '/grammar', icon: '✍️', done: false),
  ];

  @override
  void initState() {
    super.initState();
    _loadDaily();
  }

  Future<void> _loadDaily() async {
    try {
      final now = DateTime.now();
      final dateStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final log = await DbHelper.instance.getDailyLog(dateStr);
      final logs = await DbHelper.instance.getDailyLogs(days: 30);

      if (mounted) {
        setState(() {
          _todaySpeakingSeconds = (log?['speaking_seconds'] ?? 0) as int;
          _streak = logs.length;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final todayMinutes = _todaySpeakingSeconds ~/ 60;
    final progress = (todayMinutes / _targetMinutes).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Daily Goals & Habit'),
        actions: [
          IconButton(
            icon: const Icon(Icons.calendar_month_outlined),
            onPressed: () => context.go('/daily/calendar'),
            tooltip: 'Learning Calendar',
          ),
          IconButton(
            icon: const Icon(Icons.tune_outlined),
            onPressed: () => context.go('/daily/plan'),
            tooltip: '7-Day Adaptive Plan',
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Daily Goal Ring Card
            Container(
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
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('TODAY\'S TARGET', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        Text('$todayMinutes / $_targetMinutes min', style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 4),
                        Text(
                          progress >= 1.0 ? '🎉 Daily goal completed!' : '${(_targetMinutes - todayMinutes).clamp(0, 99)} min remaining',
                          style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 76,
                    height: 76,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CircularProgressIndicator(
                          value: progress,
                          strokeWidth: 8,
                          backgroundColor: Colors.white24,
                          valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                        Text('${(progress * 100).toInt()}%', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                      ],
                    ),
                  ),
                ],
              ),
            ).animate().fadeIn(duration: 400.ms),
            const SizedBox(height: 16),

            // Streak & Plan Action Buttons
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.darkCard,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.darkBorder),
                    ),
                    child: Row(
                      children: [
                        const Text('🔥', style: TextStyle(fontSize: 22)),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Active Streak', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                            Text('$_streak Days', style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w800, fontSize: 14)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    onTap: () => context.go('/daily/plan'),
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.darkCard,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.primary.withOpacity(0.4)),
                      ),
                      child: const Row(
                        children: [
                          Text('📅', style: TextStyle(fontSize: 22)),
                          SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('7-Day Plan', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                              Text('View Roadmap →', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 13)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ).animate(delay: 100.ms).fadeIn(),
            const SizedBox(height: 24),

            Text('Today\'s Practice Checklist', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),

            ..._tasks.map((t) => Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppColors.darkCard,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.darkBorder),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    leading: Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(t.icon, style: const TextStyle(fontSize: 20)),
                    ),
                    title: Text(t.title, style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 14)),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(t.desc, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                    ),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.textMuted),
                    onTap: () => context.go(t.route),
                  ),
                )),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
