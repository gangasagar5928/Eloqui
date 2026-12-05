import 'package:flutter_test/flutter_test.dart';
import 'package:eloqui/core/services/ai_engine.dart';
import 'package:eloqui/core/services/native_ffi_bridge.dart';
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

    test('Provides detailed knowledge and coaching on networking and TCP/IP', () async {
      final response = await engine.chat('I want to discuss about networking what is IP and TCP');
      expect(response.toLowerCase(), contains('ip'));
      expect(response.toLowerCase(), contains('tcp'));
      expect(response.toLowerCase(), contains('packet'));
      expect(response, isNot(contains('Fascinating point! In your opinion')));
      expect(response, isNot(contains('That is an interesting perspective!')));
    });

    test('Provides structured explanation and coaching on physics', () async {
      final response = await engine.chat("let's learn some physics");
      expect(response.toLowerCase(), contains('physics'));
      expect(response.toLowerCase(), anyOf(contains('mechanics'), contains('gravity'), contains('quantum')));
      expect(response, isNot(contains('Fascinating point! In your opinion')));
      expect(response, isNot(contains('That is an interesting perspective!')));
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

    test('NativeFFIBridge correctly identifies all canned C++ stubs', () {
      final bridge = NativeFFIBridge.instance;
      expect(bridge.isStubResponse('That is an interesting perspective! Could you elaborate on what led you to that conclusion, and share a specific example?'), isTrue);
      expect(bridge.isStubResponse('Well expressed! If someone offered an alternative point of view on this topic, what counterargument might they raise?'), isTrue);
      expect(bridge.isStubResponse('You explained that clearly! How has your experience with this topic shaped your view over the past few years?'), isTrue);
      expect(bridge.isStubResponse("Great insight! To elevate your vocabulary, consider incorporating advanced connectors like 'Consequently' or 'In contrast'. What other factors come into play?"), isTrue);
      expect(bridge.isStubResponse('Fascinating point! In your opinion, how will this situation evolve over the next decade?'), isTrue);
      expect(bridge.isStubResponse('In computer networking, IP handles addressing and TCP guarantees reliable delivery.'), isFalse);
    });
  });
}
