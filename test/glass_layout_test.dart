import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eloqui/core/widgets/glass.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('GlassNavBar has compact bottom height, not screen height', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          extendBody: false,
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

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final navBarFinder = find.byType(GlassNavBar);
    expect(navBarFinder, findsOneWidget);

    final size = tester.getSize(navBarFinder);
    debugPrint('GlassNavBar size: $size');
    expect(size.height, lessThan(120.0));
  });

  testWidgets('GlassSurface inside Expanded Row sizes TextField properly', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const SizedBox(width: 44, height: 44),
              Expanded(
                child: GlassSurface(
                  padding: EdgeInsets.zero,
                  borderRadius: 26,
                  child: TextField(
                    controller: controller,
                    decoration: const InputDecoration(hintText: 'Type here...'),
                  ),
                ),
              ),
              const SizedBox(width: 44, height: 44),
            ],
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final textFieldFinder = find.byType(TextField);
    expect(textFieldFinder, findsOneWidget);
    final size = tester.getSize(textFieldFinder);
    debugPrint('TextField size: $size');
    expect(size.width, greaterThan(200.0));
    expect(size.height, greaterThan(30.0));
  });
}
