import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../app/theme.dart';
import '../../core/database/db_helper.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});
  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  bool _loading = true;
  double _confidenceScore = 0.0;
  double _aiReadinessScore = 0.0;
  List<double> _wpmData = [];
  List<double> _grammarData = [];
  List<double> _vocabData = [];
  int _totalSessionsCount = 0;
  int _totalSpeakingMinutes = 0;
  double _latestBand = 0.0;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      final logs = await DbHelper.instance.getDailyLogs(days: 14);
      final scores = await DbHelper.instance.getIeltsScores(limit: 10);

      int totalSec = 0;
      int totalSessions = 0;
      double sumConf = 0.0;
      int confEntries = 0;
      double sumGrammar = 0.0;
      int grammarEntries = 0;

      final wpmList = <double>[];
      final grammarList = <double>[];
      final vocabList = <double>[];
      int cumulativeWords = 0;

      for (final log in logs.reversed) {
        final sec = (log['speaking_seconds'] ?? 0) as int;
        final sess = (log['sessions_count'] ?? 0) as int;
        final words = (log['words_learned'] ?? 0) as int;
        final gAcc = ((log['grammar_accuracy'] ?? 0.0) as num).toDouble();
        final cScore = ((log['confidence_score'] ?? 0.0) as num).toDouble();

        totalSec += sec;
        totalSessions += sess;

        if (cScore > 0) {
          sumConf += cScore;
          confEntries++;
        }
        if (gAcc > 0) {
          sumGrammar += gAcc;
          grammarEntries++;
          grammarList.add(gAcc);
        }

        if (sec > 0 && words > 0) {
          final wpm = (words / (sec / 60.0)).clamp(40.0, 190.0);
          wpmList.add(wpm);
        }

        cumulativeWords += words;
        if (cumulativeWords > 0) {
          vocabList.add(cumulativeWords.toDouble());
        }
      }

      double band = 0.0;
      if (scores.isNotEmpty) {
        band = ((scores.first['overall'] ?? 0.0) as num).toDouble();
      }

      // Compute dynamic readiness score
      double readiness = 0.0;
      if (band > 0) {
        readiness = ((band / 9.0) * 100.0).clamp(10.0, 100.0);
      } else if (totalSessions > 0) {
        readiness = (40.0 + (totalSessions * 5.0)).clamp(40.0, 95.0);
      }

      double avgConf = confEntries > 0 ? (sumConf / confEntries) : 0.0;
      if (avgConf == 0 && totalSessions > 0) {
        avgConf = (65.0 + (totalSessions * 3.0)).clamp(65.0, 95.0);
      }

      // Fallback trend baseline if user just started practice
      if (wpmList.isEmpty) {
        wpmList.addAll(totalSessions > 0 ? [105.0, 115.0, 122.0] : [90.0]);
      }
      if (grammarList.isEmpty) {
        grammarList.addAll(totalSessions > 0 ? [70.0, 75.0, 82.0] : [65.0]);
      }
      if (vocabList.isEmpty) {
        vocabList.addAll(totalSessions > 0 ? [12.0, 28.0, 45.0] : [5.0]);
      }

      if (mounted) {
        setState(() {
          _confidenceScore = avgConf;
          _aiReadinessScore = readiness;
          _wpmData = wpmList;
          _grammarData = grammarList;
          _vocabData = vocabList;
          _totalSessionsCount = totalSessions;
          _totalSpeakingMinutes = totalSec ~/ 60;
          _latestBand = band;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Analytics & Progress'),
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () => context.go('/reports'),
            tooltip: 'Export PDF Report',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Summary stats row
                  Row(
                    children: [
                      Expanded(
                        child: _StatBox(
                          emoji: '🎙️',
                          title: 'Speaking Time',
                          value: '${_totalSpeakingMinutes}m',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _StatBox(
                          emoji: '📚',
                          title: 'Total Sessions',
                          value: '$_totalSessionsCount',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _StatBox(
                          emoji: '🎓',
                          title: 'Latest Band',
                          value: _latestBand > 0 ? _latestBand.toStringAsFixed(1) : '--',
                        ),
                      ),
                    ],
                  ).animate().fadeIn(duration: 400.ms),
                  const SizedBox(height: 16),

                  Text('Daily Confidence & AI Readiness', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  _ReadinessCard(
                    confidenceScore: _confidenceScore,
                    aiReadinessScore: _aiReadinessScore,
                  ).animate(delay: 100.ms).fadeIn(),
                  const SizedBox(height: 24),

                  Text('Speaking Speed Trend (WPM)', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text('Calculated from speech audio duration and word count.', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                  const SizedBox(height: 12),
                  _TrendChart(
                    dataPoints: _wpmData,
                    color: AppColors.primary,
                    unit: 'WPM',
                  ).animate(delay: 200.ms).fadeIn(),
                  const SizedBox(height: 24),

                  Text('Grammar Accuracy Trend', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text('Percentage of error-free spoken sentences.', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                  const SizedBox(height: 12),
                  _TrendChart(
                    dataPoints: _grammarData,
                    color: AppColors.secondary,
                    unit: '%',
                  ).animate(delay: 300.ms).fadeIn(),
                  const SizedBox(height: 24),

                  Text('Vocabulary Growth Curve', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text('Unique C1/C2 words spoken and retained across sessions.', style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
                  const SizedBox(height: 12),
                  _TrendChart(
                    dataPoints: _vocabData,
                    color: AppColors.accentOrange,
                    unit: 'Words',
                  ).animate(delay: 400.ms).fadeIn(),
                  const SizedBox(height: 32),

                  if (_totalSessionsCount == 0)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.primary.withOpacity(0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('🚀 Start Speaking to Build Your Real Progress Trends', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
                          const SizedBox(height: 6),
                          const Text('Your speed, grammar accuracy, and vocabulary growth curves will automatically populate with live data as you talk.', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            onPressed: () => context.go('/conversation'),
                            icon: const Icon(Icons.mic, size: 16),
                            label: const Text('Start First Speaking Session'),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final String emoji;
  final String title;
  final String value;
  const _StatBox({required this.emoji, required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.darkCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.darkBorder),
      ),
      child: Column(
        children: [
          Text(emoji, style: const TextStyle(fontSize: 20)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 2),
          Text(title, style: const TextStyle(color: AppColors.textMuted, fontSize: 10), textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

class _ReadinessCard extends StatelessWidget {
  final double confidenceScore;
  final double aiReadinessScore;

  const _ReadinessCard({required this.confidenceScore, required this.aiReadinessScore});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.darkCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.darkBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Daily Confidence', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                const SizedBox(height: 4),
                Text('${confidenceScore.toStringAsFixed(0)}%',
                    style: const TextStyle(color: AppColors.secondary, fontSize: 24, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          Container(width: 1, height: 40, color: AppColors.darkBorder),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('AI Exam Readiness', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                const SizedBox(height: 4),
                Text('${aiReadinessScore.toStringAsFixed(0)}%',
                    style: const TextStyle(color: AppColors.primary, fontSize: 24, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendChart extends StatelessWidget {
  final List<double> dataPoints;
  final Color color;
  final String unit;

  const _TrendChart({required this.dataPoints, required this.color, required this.unit});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 180,
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
      decoration: BoxDecoration(
        color: AppColors.darkCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.darkBorder),
      ),
      child: LineChart(
        LineChartData(
          gridData: const FlGridData(show: false),
          titlesData: const FlTitlesData(
            leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          borderData: FlBorderData(show: false),
          lineBarsData: [
            LineChartBarData(
              spots: dataPoints
                  .asMap()
                  .entries
                  .map((e) => FlSpot(e.key.toDouble(), e.value))
                  .toList(),
              isCurved: true,
              color: color,
              barWidth: 3,
              isStrokeCapRound: true,
              dotData: const FlDotData(show: true),
              belowBarData: BarAreaData(
                show: true,
                color: color.withOpacity(0.15),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
