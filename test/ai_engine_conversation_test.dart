import 'package:flutter_test/flutter_test.dart';
import 'package:eloqui/core/services/ai_engine.dart';
import 'package:eloqui/core/models/conversation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SmartContextAIEngine Conversational Upgrades', () {
    late SmartContextAIEngine engine;

    setUp(() {
      engine = SmartContextAIEngine();
    });

    test('Recognizes user introduction and personalizes greeting with name', () async {
      final response = await engine.chat('hello my name is Aman Kumar Singh');
      expect(response, contains('Aman'));
      expect(response, contains('Eloqui'));
      expect(response, isNot(contains('That is a well-articulated thought')));
    });

    test('Answers capability inquiry with comprehensive feature breakdown', () async {
      final response = await engine.chat('what can you do');
      expect(response, contains('IELTS'));
      expect(response, contains('TOEFL'));
      expect(response, contains('PTE'));
      expect(response.toLowerCase(), contains('grammar'));
      expect(response, isNot(contains('That is a well-articulated thought')));
    });

    test('Handles general conversational questions naturally', () async {
      final response = await engine.chat('how are you doing today?');
      expect(response.toLowerCase(), contains('doing'));
      expect(response.toLowerCase(), contains('day'));
      expect(response, isNot(contains('That is a well-articulated thought')));
    });

    test('Suggests engaging topics when asked for advice', () async {
      final response = await engine.chat('what should we talk about?');
      expect(response, contains('Travel'));
      expect(response, contains('Technology'));
      expect(response, contains('Goals'));
    });

    test('Multi-turn conversation does not loop on identical canned text', () async {
      final history = <Message>[];

      final turn1 = await engine.chat('hello my name is Aman Kumar Singh', historySummary: history);
      history.add(Message(conversationId: '1', role: 'assistant', content: turn1));
      history.add(Message(conversationId: '1', role: 'user', content: 'what can you do'));

      final turn2 = await engine.chat('what can you do', historySummary: history);
      history.add(Message(conversationId: '1', role: 'assistant', content: turn2));
      history.add(Message(conversationId: '1', role: 'user', content: 'tell me about your IELTS features'));

      final turn3 = await engine.chat('tell me about your IELTS features', historySummary: history);

      expect(turn1, isNot(equals(turn2)));
      expect(turn2, isNot(equals(turn3)));
      expect(turn1, isNot(equals(turn3)));
      expect(turn1, isNot(contains('That is a well-articulated thought')));
      expect(turn2, isNot(contains('That is a well-articulated thought')));
      expect(turn3, isNot(contains('That is a well-articulated thought')));
    });
  });
}
