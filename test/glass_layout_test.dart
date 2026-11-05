import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eloqui/core/widgets/glass.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('GlassNavBar has compact bottom height, not screen height', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          extendBody: true,
          body: const Center(child: Text('Body Content')),
          bottomNavigationBar: GlassNavBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            destinations: const [
              (icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Home'),
              (icon: Icons.chat_bubble_outline, selectedIcon: Icons.chat_bubble, label: 'Speak'),
            ],
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final navBarFinder = find.byType(GlassNavBar);
    expect(navBarFinder, findsOneWidget);

    final size = tester.getSize(navBarFinder);
    debugPrint('GlassNavBar size: $size');

    // Bottom nav bar height should be compact (e.g. 50-100px), NOT 600px!
    expect(size.height, lessThan(120.0));
  });
}
