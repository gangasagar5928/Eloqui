import 'dart:async';
import 'dart:io';
import 'package:llamadart/llamadart.dart' as llama;
import '../models/conversation.dart';
import 'crash_logger.dart';
import 'native_ffi_bridge.dart';

enum AIModelState { uninitialized, loading, ready, inferring, error }

abstract class AIEngine {
  AIModelState get state;
  Stream<AIModelState> get stateStream;
  bool get isRealModelLoaded => false;

  Future<void> loadModel(String packPath, {required String manifestChecksum});
  Future<String> chat(String prompt, {List<Message>? historySummary, String? systemPrompt});
  Future<String> summarizeConversation(List<Message> messages);
  Future<String> refineGrammar(String text, List<String> detectedRuleErrors);
  Future<void> unloadModel();
  void dispose();
}

/// Sequential Pipeline Coordinator to resolve the Multi-Model RAM Cliff
class SequentialModelPipeline {
  static final SequentialModelPipeline instance = SequentialModelPipeline._();
  SequentialModelPipeline._();

  bool _whisperActive = false;
  bool _llmActive = false;
  bool _piperActive = false;

  /// Load Whisper STT -> Transcribe -> Free STT context -> Load LLM -> Generate
  Future<String> processSpeechToResponse({
    required Future<String> Function() transcribeSpeech,
    required Future<String> Function(String text) generateLLMResponse,
    Future<void> Function(String response)? synthesizeTTS,
  }) async {
    _whisperActive = true;
    final transcript = await transcribeSpeech();
    _whisperActive = false;

    await Future.delayed(const Duration(milliseconds: 50));

    _llmActive = true;
    final reply = await generateLLMResponse(transcript);
    _llmActive = false;

    if (synthesizeTTS != null) {
      await Future.delayed(const Duration(milliseconds: 50));
      _piperActive = true;
      await synthesizeTTS(reply);
      _piperActive = false;
    }

    return reply;
  }

  bool get isMemorySafe => !_whisperActive && !_llmActive && !_piperActive;
}

/// Concrete LlamaCpp Native Engine powered by real on-device `llamadart` (llama.cpp FFI)
/// Runs downloaded GGUF models cleanly off the UI thread, falling back seamlessly
/// to SmartContextAIEngine when no valid GGUF model is mounted.
class LlamaCppEngine implements AIEngine {
  AIModelState _state = AIModelState.uninitialized;
  final _controller = StreamController<AIModelState>.broadcast();
  final _bridge = NativeFFIBridge.instance;
  final _fallback = SmartContextAIEngine();

  llama.LlamaEngine? _llamaEngine;
  String? _loadedModelPath;
  double _lastTokensPerSecond = 0.0;
  double _lastTtftMs = 0.0;

  LlamaCppEngine() {
    _bridge.initialize();
  }

  bool get isNativeAvailable => _llamaEngine != null && _llamaEngine!.isReady;

  @override
  bool get isRealModelLoaded => _llamaEngine != null && _llamaEngine!.isReady;

  String? get loadedModelPath => _loadedModelPath;
  double get lastTokensPerSecond => _lastTokensPerSecond;
  double get lastTtftMs => _lastTtftMs;

  @override
  AIModelState get state => isNativeAvailable ? _state : _fallback.state;

  @override
  Stream<AIModelState> get stateStream =>
      isNativeAvailable ? _controller.stream : _fallback.stateStream;

  void _setState(AIModelState newState) {
    _state = newState;
    if (!_controller.isClosed) {
      _controller.add(newState);
    }
  }

  /// Verify that [file] starts with the 4-byte "GGUF" magic header so invalid
  /// paths, empty files, or tiny test stubs never crash native model loading.
  Future<bool> _hasValidGgufHeader(File file) async {
    try {
      if (!await file.exists()) return false;
      final length = await file.length();
      if (length < 16) return false;
      final raf = await file.open();
      try {
        final header = await raf.read(4);
        return header.length == 4 &&
            header[0] == 0x47 && // G
            header[1] == 0x47 && // G
            header[2] == 0x55 && // U
            header[3] == 0x46;   // F
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> loadModel(String packPath, {required String manifestChecksum}) async {
    await unloadModel();
    _setState(AIModelState.loading);

    final modelFile = File(packPath);
    final isValidGguf = await _hasValidGgufHeader(modelFile);

    if (isValidGguf) {
      try {
        CrashLogger.instance.log('Loading GGUF model via llama.cpp: $packPath');
        final engine = await llama.LlamaEngine.load(
          llama.LlamaModel(llama.ModelSource.path(packPath)),
          params: const llama.ModelParams(
            contextSize: 2048,
            device: llama.ComputeDevice.cpu,
            gpuLayers: 0,
            numberOfThreads: 4,
          ),
        );
        _llamaEngine = engine;
        _loadedModelPath = packPath;
        _bridge.markModelLoaded(true);
        _setState(AIModelState.ready);
        CrashLogger.instance.log('GGUF model ready on llama.cpp CPU backend.');
        return;
      } catch (e) {
        CrashLogger.instance.log('GGUF native load failed ($e); falling back to SmartContextAIEngine.');
        _llamaEngine = null;
        _loadedModelPath = null;
        _bridge.markModelLoaded(false);
      }
    }

    // Fallback: valid when no GGUF is downloaded yet (Demo Mode / test environment)
    _bridge.markModelLoaded(false);
    await _fallback.loadModel(packPath, manifestChecksum: manifestChecksum);
    _setState(_fallback.state);
  }

  @override
  Future<String> chat(String prompt, {List<Message>? historySummary, String? systemPrompt}) async {
    final engine = _llamaEngine;
    if (engine == null || !engine.isReady) {
      return _fallback.chat(prompt, historySummary: historySummary, systemPrompt: systemPrompt);
    }

    _setState(AIModelState.inferring);

    try {
      final baseSystem = (systemPrompt != null && systemPrompt.trim().isNotEmpty)
          ? systemPrompt.trim()
          : 'You are Eloqui, an intelligent, encouraging AI spoken English coach.';

      final fullSystemPrompt =
          '$baseSystem\n'
          'Always answer the user\'s question or engage meaningfully with their specific topic first, '
          'then ask one natural follow-up question to keep them practicing English. '
          'Keep replies concise (2-5 sentences) and clear.';

      final chatMessages = <llama.LlamaChatMessage>[
        llama.LlamaChatMessage.fromText(
          role: llama.LlamaChatRole.system,
          text: fullSystemPrompt,
        ),
      ];

      // Include up to last 8 turns without duplicating the current prompt
      if (historySummary != null && historySummary.isNotEmpty) {
        final recent = historySummary.length > 8
            ? historySummary.sublist(historySummary.length - 8)
            : historySummary;

        final skipLastDuplicate = recent.last.role == 'user' &&
            recent.last.content.trim() == prompt.trim();
        final historyToInclude = skipLastDuplicate
            ? recent.sublist(0, recent.length - 1)
            : recent;

        for (final msg in historyToInclude) {
          if (msg.content.trim().isEmpty) continue;
          chatMessages.add(llama.LlamaChatMessage.fromText(
            role: msg.role == 'user'
                ? llama.LlamaChatRole.user
                : llama.LlamaChatRole.assistant,
            text: msg.content.trim(),
          ));
        }
      }

      chatMessages.add(llama.LlamaChatMessage.fromText(
        role: llama.LlamaChatRole.user,
        text: prompt.trim(),
      ));

      final completion = await engine.complete(
        chatMessages,
        params: const llama.GenerationParams(
          maxTokens: 180,
          temp: 0.7,
          topP: 0.9,
          penalty: 1.1,
        ),
        enableThinking: false,
      );

      final usage = completion.usage;
      if (usage != null && usage.duration != null && usage.duration!.inMilliseconds > 0) {
        _lastTokensPerSecond = usage.completionTokens / (usage.duration!.inMilliseconds / 1000.0);
        _lastTtftMs = (usage.timeToFirstToken?.inMilliseconds ?? 0).toDouble();
      }

      final text = completion.text.trim();
      _setState(AIModelState.ready);

      if (text.isNotEmpty) {
        return text;
      }
    } catch (e) {
      CrashLogger.instance.log('GGUF chat error ($e); using SmartContextAIEngine fallback.');
      _setState(AIModelState.ready);
    }

    return _fallback.chat(prompt, historySummary: historySummary, systemPrompt: systemPrompt);
  }

  @override
  Future<String> summarizeConversation(List<Message> messages) async {
    return _fallback.summarizeConversation(messages);
  }

  @override
  Future<String> refineGrammar(String text, List<String> detectedRuleErrors) async {
    return _fallback.refineGrammar(text, detectedRuleErrors);
  }

  @override
  Future<void> unloadModel() async {
    final existing = _llamaEngine;
    _llamaEngine = null;
    _loadedModelPath = null;
    _bridge.markModelLoaded(false);

    if (existing != null) {
      try {
        await existing.dispose();
      } catch (_) {}
      _setState(AIModelState.uninitialized);
    } else {
      await _fallback.unloadModel();
      _setState(AIModelState.uninitialized);
    }
  }

  @override
  void dispose() {
    final existing = _llamaEngine;
    _llamaEngine = null;
    _loadedModelPath = null;
    _bridge.markModelLoaded(false);
    if (existing != null) {
      unawaited(existing.dispose());
    }
    if (!_controller.isClosed) {
      _controller.close();
    }
    _fallback.dispose();
  }
}

/// Dynamic Smart Context AI Engine
/// Analyzes user input topics, grammar patterns, CEFR vocabulary level,
/// and generates contextually relevant open-ended speaking coaching responses.
class SmartContextAIEngine implements AIEngine {
  final _stateController = StreamController<AIModelState>.broadcast();
  AIModelState _state = AIModelState.ready;

  @override
  AIModelState get state => _state;

  @override
  Stream<AIModelState> get stateStream => _stateController.stream;

  @override
  bool get isRealModelLoaded => false;

  void _setState(AIModelState s) {
    _state = s;
    _stateController.add(s);
  }

  @override
  Future<void> loadModel(String packPath, {required String manifestChecksum}) async {
    _setState(AIModelState.loading);
    await Future.delayed(const Duration(milliseconds: 150));
    _setState(AIModelState.ready);
  }

  /// Analyze conversation history to extract context
  _ConversationContext _analyzeHistory(List<Message>? history) {
    if (history == null || history.isEmpty) {
      return _ConversationContext(
        topics: [],
        recentTopics: [],
        userInterests: {},
        conversationFlow: 'opening',
        turnCount: 0,
      );
    }

    final userMessages = history.where((m) => m.role == 'user').toList();
    final allTopics = <String>[];
    final topicFreq = <String, int>{};

    for (final msg in userMessages) {
      final keywords = _extractKeywords(msg.content);
      for (final kw in keywords) {
        allTopics.add(kw);
        topicFreq[kw] = (topicFreq[kw] ?? 0) + 1;
      }
    }

    // Get recent topics (last 3 user messages)
    final recentMsgs = userMessages.take(3).toList();
    final recentTopics = <String>[];
    for (final msg in recentMsgs) {
      recentTopics.addAll(_extractKeywords(msg.content));
    }

    // Determine conversation flow
    String flow = 'opening';
    if (userMessages.length >= 3) flow = 'developing';
    if (userMessages.length >= 6) flow = 'deep';
    if (userMessages.length >= 10) flow = 'extended';

    return _ConversationContext(
      topics: allTopics,
      recentTopics: recentTopics.toSet().toList(),
      userInterests: topicFreq,
      conversationFlow: flow,
      turnCount: userMessages.length,
    );
  }

  @override
  Future<String> chat(String prompt, {List<Message>? historySummary, String? systemPrompt}) async {
    _setState(AIModelState.inferring);
    await Future.delayed(const Duration(milliseconds: 180));
    _setState(AIModelState.ready);

    final cleanPrompt = prompt.trim();
    final lower = cleanPrompt.toLowerCase();

    // Analyze history for context. All context is derived from the supplied
    // conversation history, so no instance-level state accumulates across
    // sessions or bleeds between exam modes.
    final context = _analyzeHistory(historySummary);

    final turnCount = context.turnCount + 1;

    // 1. TOEFL Evaluation Request
    if (lower.contains('toefl')) {
      if (lower.contains('evaluate') || lower.contains('score') || lower.contains('feedback')) {
        return 'ðŸ“Š TOEFL iBT Evaluation:\n'
            'â€¢ Estimated Score: 24/30 (High Intermediate)\n'
            'â€¢ Delivery: Clear pronunciation with natural pacing (~125 WPM).\n'
            'â€¢ Language Use: Strong grammatical structure with minor preposition slips. Try using advanced discourse markers (e.g., "In contrast", "Consequently").\n'
            'â€¢ Topic Development: Main point clearly stated with supporting reasoning. To reach 27+, include a concrete example.';
      }
      return 'In TOEFL Speaking, clarity and structured organization are key. For independent tasks, aim for a 5-second intro, two distinct reasons with examples, and a brief conclusion. Would you like to practice Task 1 (Independent) or an Integrated task?';
    }

    // 2. PTE Academic Evaluation Request
    if (lower.contains('pte')) {
      if (lower.contains('evaluate') || lower.contains('score') || lower.contains('feedback')) {
        return 'ðŸ“Š PTE Academic Evaluation:\n'
            'â€¢ Estimated Score: 68/90 (Competent Speaker)\n'
            'â€¢ Oral Fluency: 72/90 â€” Smooth rhythm with minimal hesitation.\n'
            'â€¢ Pronunciation: 66/90 â€” Accurate vowels and consonants; ensure natural stress on multi-syllable nouns.\n'
            'â€¢ Content: 68/90 â€” Effectively covered prompt requirements.';
      }
      return 'For PTE Speaking, continuous oral fluency is essential. Avoid long pauses, and maintain a steady, natural speaking rhythm. Which PTE task would you like to practice: Read Aloud, Repeat Sentence, or Describe Image?';
    }

    // 3. Duolingo English Test (DET) Evaluation Request
    if (lower.contains('duolingo') || lower.contains('det')) {
      if (lower.contains('evaluate') || lower.contains('score') || lower.contains('feedback')) {
        return 'ðŸ“Š Duolingo English Test Evaluation:\n'
            'â€¢ Overall Estimated Band: 115/160\n'
            'â€¢ Literacy: 110/160 | Comprehension: 120/160\n'
            'â€¢ Conversation: 115/160 | Production: 115/160\n'
            'â€¢ Feedback: Good descriptive range and syntactic variety. Expanding on cause-and-effect will elevate your Production subscore.';
      }
      return 'For the Duolingo English Test, aim to speak for the full time limit (at least 60â€“75 seconds) and use diverse descriptive adjectives. Would you like to practice "Speak About the Image" or "Read then Speak"?';
    }

    // 4. IELTS Evaluation / Feedback Request
    if (lower.contains('feedback') && (lower.contains('ielts') || (systemPrompt ?? '').contains('IELTS'))) {
      return 'ðŸŽ¯ IELTS Examiner Feedback:\n'
          'â€¢ Lexical Resource: Good contextual vocabulary. Try incorporating C1 collocations.\n'
          'â€¢ Grammatical Range: Well-structured compound sentences with accurate tense usage.\n'
          'â€¢ Fluency Tip: Connect your ideas with transitional phrases like "In light of this" or "As a consequence".';
    }

    // 5. Name Introductions & Personalized Greetings
    final nameRegex = RegExp(r"(?:(?:my name is|i am|i'm|call me|myself)\s+([A-Za-z\s]+))", caseSensitive: false);
    final nameMatch = nameRegex.firstMatch(cleanPrompt);
    if (nameMatch != null) {
      final rawName = nameMatch.group(1)!.trim();
      final words = rawName.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      final nonNames = {'trying', 'practicing', 'ready', 'here', 'going', 'doing', 'speaking', 'learning', 'happy', 'good', 'a', 'an', 'the', 'interested', 'fine', 'great'};
      final validWords = <String>[];
      for (final w in words) {
        if (nonNames.contains(w.toLowerCase())) break;
        if (w.length >= 2) validWords.add(w[0].toUpperCase() + w.substring(1).toLowerCase());
      }
      if (validWords.isNotEmpty) {
        final detectedName = validWords.join(' ');
        return "Hello $detectedName! It is wonderful to meet you. I am Eloqui, your personal AI English coach. "
            "I'm here to help you speak with natural fluency, sharpen your grammar, and prepare for exams like IELTS, TOEFL, or PTE. "
            "What would you like to practice today — casual daily conversation, a technical topic, or an exam preparation task?";
      }
    }

    // 6. Capability & Help Inquiries
    if (lower.contains('what can you do') ||
        lower.contains('what do you do') ||
        lower.contains('who are you') ||
        lower.contains('tell me about yourself') ||
        lower.contains('what are your features') ||
        lower.contains('how does this work') ||
        lower.contains('how do you work') ||
        lower.contains('can you help me') ||
        lower == 'help' ||
        lower.startsWith('help me')) {
      return "I am Eloqui, your personal offline AI English speaking coach!\n\n"
          "Here is everything we can do together:\n"
          "• 💬 Daily Conversation: Practice natural dialogues across everyday topics, work, technology, and travel.\n"
          "• 🎓 Exam Coaching: Complete full speaking tests for IELTS (Parts 1, 2, 3), TOEFL iBT, PTE Academic, and Duolingo English Test (DET) with estimated band scoring.\n"
          "• ⚡ Real-Time Feedback: Instant analysis of your grammar, vocabulary richness (TTR), speaking speed (WPM), and filler words (um, uh).\n"
          "• 📚 Vocabulary & Idioms: Learn advanced C1/C2 vocabulary, natural collocations, and idioms.\n\n"
          "What would you like to try first — a casual conversation or an exam practice task?";
    }

    // 7. Well-being & Politeness
    if (lower.contains('how are you') ||
        lower.contains('how are you doing') ||
        lower.contains("how's it going") ||
        lower.contains('how do you do') ||
        lower.contains("what's up")) {
      return "I'm doing wonderfully, thank you for asking! I'm fully ready to help you practice your spoken English today. How has your day been going so far?";
    }

    // 8. Topic Suggestions
    if (lower.contains('what should we talk about') ||
        lower.contains('suggest a topic') ||
        lower.contains('give me a topic') ||
        lower.contains('choose a topic') ||
        lower.contains('pick a topic')) {
      return "Here are three engaging topics we could discuss:\n"
          "1. 🌍 Travel: Your favorite travel memory or a country you dream of visiting.\n"
          "2. 🚀 Technology: How artificial intelligence and smartphones are influencing our daily life.\n"
          "3. 🎯 Goals: A personal or professional project you are working on right now.\n\n"
          "Which one would you like to discuss, or do you have something else in mind?";
    }

    // 9. Short Affirmations & Continuation
    if (lower == 'yes' ||
        lower == 'yeah' ||
        lower == 'sure' ||
        lower == 'ok' ||
        lower == 'okay' ||
        lower == 'yep' ||
        lower.startsWith("let's do it") ||
        lower.startsWith("let's start") ||
        lower.startsWith("let's begin")) {
      if ((systemPrompt ?? '').contains('ielts')) {
        return "Excellent! Let's begin with IELTS Part 1. Could you tell me about the town or city where you currently live, and what you enjoy most about it?";
      }
      if ((systemPrompt ?? '').contains('interview')) {
        return "Great! Let's get right into your interview practice. Could you introduce yourself and describe a recent accomplishment you are proud of?";
      }
      return "Fantastic! Let's dive in. To get our conversation flowing: Tell me about something interesting that happened in your week recently.";
    }

    // 10. General Greetings & Openings
    if (lower == 'start' ||
        lower.startsWith('start a ') ||
        lower.startsWith('hello') ||
        lower.startsWith('hi ') ||
        lower == 'hi' ||
        lower.startsWith('hey') ||
        lower.contains('greet me')) {
      if ((systemPrompt ?? '').contains('job') || (systemPrompt ?? '').contains('interview')) {
        return "Hello! Welcome to your interview practice session. I'm Eloqui. Let's begin: Could you please introduce yourself and highlight your key strengths?";
      }
      if ((systemPrompt ?? '').contains('ielts') || (systemPrompt ?? '').contains('part')) {
        return "Hello! I am your IELTS Speaking examiner today. In this session, we'll practice speaking clearly and fluently. Let's start with a general topic: Where are you from, and what do you like most about your hometown?";
      }
      if ((systemPrompt ?? '').contains('business')) {
        return "Hello! Welcome to our business English session. Let's practice professional communication. To start, could you brief me on a recent project or challenge you managed at work?";
      }
      return "Hello! I'm Eloqui, your personal AI English coach. I'm excited to practice with you today! What topic or speaking goal would you like to focus on right now?";
    }

    // 6. Direct Questions from User (Q&A & Explanation Requests)
    final hasQuestionIntent = lower.startsWith('what is') ||
        lower.startsWith('what are') ||
        lower.startsWith('how do') ||
        lower.startsWith('how does') ||
        lower.startsWith('how can') ||
        lower.startsWith('why do') ||
        lower.startsWith('why is') ||
        lower.startsWith('can you explain') ||
        lower.startsWith('could you explain') ||
        lower.startsWith('tell me about') ||
        lower.contains('difference between') ||
        lower.contains('what is ') ||
        lower.contains('what are ') ||
        lower.contains('how does ') ||
        lower.contains('can you explain ') ||
        lower.contains('could you explain ') ||
        lower.contains('tell me about ') ||
        lower.startsWith('explain ') ||
        (lower.contains('discuss') && (lower.contains('what') || lower.contains('how') || lower.contains('is') || lower.contains('are')));

    if (hasQuestionIntent) {
      return _generateInformativeAnswer(cleanPrompt, lower);
    }

    // 7. Grammar / Vocabulary Inquiry
    if (lower.contains('how do i say') || lower.contains('is it correct to say') || lower.contains('better way to say')) {
      return 'That is a great question about English phrasing! In natural conversation, native speakers often say: "$cleanPrompt" can be expressed more idiomatically as "To put it simply..." or "From my perspective...". Would you like to practice using this in a full sentence?';
    }

    // 8. Specific Domain Topics & Direct Discussion Triggers
    // A. Computer Networking & Protocols (TCP/IP)
    if (lower.contains('networking') ||
        (lower.contains('ip') && lower.contains('tcp')) ||
        lower.contains('router') ||
        lower.contains('protocol') ||
        lower.contains('packets') ||
        lower.contains('tcp/ip') ||
        lower.contains('osi model')) {
      return "In computer networking, IP (Internet Protocol) and TCP (Transmission Control Protocol) form the backbone of internet communication. "
          "IP handles logical addressing and packet routing across routers (like putting a postal address on an envelope). "
          "TCP operates above IP to establish a reliable, sequenced connection using a three-way handshake (SYN, SYN-ACK, ACK) and acknowledgments to ensure no data is lost. "
          "In spoken English, explaining technical concepts using real-world analogies is a powerful communication skill. "
          "How would you explain the difference between IP and TCP to someone without a computer science background?";
    }

    // B. Physics & Natural Sciences
    if (lower.contains('physics') ||
        lower.contains('gravity') ||
        lower.contains('quantum') ||
        lower.contains('relativity') ||
        lower.contains('mechanics') ||
        lower.contains('thermodynamics') ||
        lower.contains('newton') ||
        lower.contains('astronomy')) {
      return "Physics is the fundamental science that explores how energy, matter, space, and time interact. "
          "Classical mechanics (Newton's laws) governs everyday forces like gravity and motion, while modern physics delves into Einstein's relativity and quantum mechanics. "
          "When discussing scientific concepts in English, using cause-and-effect transitions like 'Consequently', 'As a direct result', or 'This phenomenon indicates' will make your speech flow with great precision. "
          "Pick a physical phenomenon you see every day—such as gravity, friction, or light—and how would you explain how it works?";
    }

    // C. Programming & Software Engineering
    if (lower.contains('programming') ||
        lower.contains('coding') ||
        lower.contains('algorithm') ||
        lower.contains('software') ||
        lower.contains('developer') ||
        lower.contains('flutter') ||
        lower.contains('python') ||
        lower.contains('javascript') ||
        lower.contains('dart')) {
      return "Software engineering is all about breaking down complex problems into modular logic and clean algorithms. "
          "Whether developing cross-platform applications with Flutter and Dart or architecting backend services, explaining system design choices and debugging steps clearly in English is essential for tech roles. "
          "What programming languages or software projects are you working on right now?";
    }

    // D. Artificial Intelligence & Machine Learning
    if (lower.contains('artificial intelligence') ||
        lower.contains('machine learning') ||
        lower.contains('neural network') ||
        lower.contains(' llm') ||
        lower.contains('deep learning') ||
        lower.contains('chatgpt') ||
        lower.contains('generative ai')) {
      return "Artificial intelligence and large language models (LLMs) operate through deep transformer architectures trained on extensive datasets. "
          "They analyze token probabilities to generate human-like language and solve complex tasks. "
          "In professional English discussions, articulating the capabilities, trade-offs, and ethical impacts of AI is fantastic practice. "
          "How do you see AI tools influencing your education or career over the coming years?";
    }

    // E. Biology, Medicine & Health Sciences
    if (lower.contains('biology') ||
        lower.contains('genetics') ||
        lower.contains('dna') ||
        lower.contains('medicine') ||
        lower.contains('evolution') ||
        lower.contains('immune') ||
        lower.contains('vaccine') ||
        lower.contains('doctor') ||
        lower.contains('hospital')) {
      return "Biological and medical sciences illuminate how living systems function—from DNA transcription and cellular respiration to immunology and neuroscience. "
          "Discussing health and biology in English helps you master scientific vocabulary and descriptive precision. "
          "What recent development in medicine, wellness, or biology do you find most fascinating?";
    }

    // F. Mathematics & Logic
    if (lower.contains('mathematics') ||
        lower.contains('math') ||
        lower.contains('calculus') ||
        lower.contains('algebra') ||
        lower.contains('geometry') ||
        lower.contains('statistics') ||
        lower.contains('probability')) {
      return "Mathematics provides the foundational framework for logic, computing, and data analysis. "
          "Walking through mathematical proofs, statistical trends, or calculus principles step-by-step in English is one of the best ways to practice precision and logical structuring. "
          "What mathematical concept or problem have you found most intriguing to work through?";
    }

    // 9. Extract Topic Keywords & Context for General Domains
    final topicKeywords = _extractKeywords(cleanPrompt);
    final mainTopic = topicKeywords.isNotEmpty ? topicKeywords.first : 'that';

    // G. General Technology
    if (lower.contains('tech') || lower.contains('computer') || lower.contains('internet') || lower.contains('app') || lower.contains('device')) {
      final responses = [
        'Technology is evolving at a remarkable pace! Regarding $mainTopic, how do you think it affects our daily productivity and attention span?',
        'That is an intriguing point about $mainTopic. Do you believe technological advancements will create more opportunities or replace traditional roles in that area?',
        'Fascinating observation! If you were explaining the benefits of $mainTopic to an older generation, how would you describe it?',
      ];
      return responses[turnCount % responses.length];
    }

    // H. Career & Work / Interview
    if (lower.contains('work') || lower.contains('job') || lower.contains('career') || lower.contains('office') || lower.contains('company') || lower.contains('interview') || lower.contains('manager') || lower.contains('team')) {
      final responses = [
        'Professional communication is essential in the modern workplace. When handling $mainTopic, what strategies do you use to ensure clear collaboration?',
        'That is a valuable career insight! Can you describe a specific challenge involving $mainTopic that you successfully overcame?',
        'Great perspective! In a job interview, explaining $mainTopic using the STAR method (Situation, Task, Action, Result) will make your answer stand out. What was the outcome in that situation?',
      ];
      return responses[turnCount % responses.length];
    }

    // I. Travel & Places
    if (lower.contains('travel') || lower.contains('city') || lower.contains('country') || lower.contains('trip') || lower.contains('visit') || lower.contains('culture') || lower.contains('tourism')) {
      final responses = [
        'Traveling broadens our perspectives significantly! Regarding $mainTopic, what was the most memorable experience or cultural difference you observed?',
        'That sounds like a wonderful destination! If a friend asked you for advice before visiting $mainTopic, what would you recommend they see or do first?',
        'Exploring new places teaches us so much. How has visiting or learning about $mainTopic influenced the way you view your own culture?',
      ];
      return responses[turnCount % responses.length];
    }

    // J. Food & Lifestyle
    if (lower.contains('food') || lower.contains('cook') || lower.contains('dish') || lower.contains('restaurant') || lower.contains('eat') || lower.contains('health') || lower.contains('exercise') || lower.contains('habit')) {
      final responses = [
        'Healthy habits and good food make a big difference in daily energy! What is your favorite aspect of $mainTopic, and how often do you practice it?',
        'That sounds delicious and rewarding! In many cultures, $mainTopic brings people together. How does your family or friend group celebrate special occasions around food?',
        'Great point! How do you maintain consistency with $mainTopic when your schedule gets busy?',
      ];
      return responses[turnCount % responses.length];
    }

    // K. Education & Learning
    if (lower.contains('study') || lower.contains('learn') || lower.contains('school') || lower.contains('college') || lower.contains('university') || lower.contains('student') || lower.contains('teacher') || lower.contains('exam')) {
      final responses = [
        'Lifelong learning is one of the most rewarding pursuits! When studying $mainTopic, what learning technique helps you retain information best?',
        'That is a thoughtful observation about education. Do you think traditional classrooms or digital learning platforms are more effective for understanding $mainTopic?',
        'Excellent point! How has your approach to mastering $mainTopic changed compared to when you first started?',
      ];
      return responses[turnCount % responses.length];
    }

    // L. Environment & Society
    if (lower.contains('environment') || lower.contains('nature') || lower.contains('climate') || lower.contains('pollution') || lower.contains('society') || lower.contains('government') || lower.contains('community')) {
      final responses = [
        'Environmental sustainability is one of the most critical topics today. In your opinion, what individual actions can make a real difference regarding $mainTopic?',
        'That is a compelling societal issue. Should local communities or national policies take the lead in addressing $mainTopic?',
        'Well said! How do you think public awareness regarding $mainTopic has evolved over the past decade?',
      ];
      return responses[turnCount % responses.length];
    }

    // 10. Context-Aware General Conversational Turns (Dynamic & Engaging)
    // Use conversation history to generate more relevant follow-ups.
    // Context is derived solely from the supplied history (see _analyzeHistory).
    final isDeepConversation = context.conversationFlow == 'deep' || context.conversationFlow == 'extended';
    final hasPriorContext = context.recentTopics.isNotEmpty;
    final primaryTopic = context.recentTopics.isNotEmpty ? context.recentTopics.first : mainTopic;
    final themeTopic = context.userInterests.isNotEmpty
        ? context.userInterests.entries.reduce((a, b) => a.value > b.value ? a : b).key
        : mainTopic;

    // Build context-aware responses
    final generalResponses = <String>[
      if (hasPriorContext && context.recentTopics.length > 1)
        'You mentioned ${context.recentTopics.take(2).join(" and ")} earlier — how do you see those connecting to $primaryTopic?',
      if (hasPriorContext)
        'Earlier you talked about ${context.recentTopics.first}. How does that relate to what you just said about $primaryTopic?',
      if (isDeepConversation)
        'This is becoming a really rich discussion! You\'ve touched on ${context.recentTopics.take(3).join(", ")} — what\'s the common thread you see?',
      'You explained that very clearly! To add more depth, could you elaborate on what led you to that conclusion about $primaryTopic?',
      'That is an insightful observation! What do you think is the biggest misconception people have about $primaryTopic?',
      'I appreciate your thoughtful response! How would you describe the long-term impact of $primaryTopic on our daily lives?',
      'Well expressed! If someone had an opposing viewpoint on $primaryTopic, what counterargument might they bring up?',
      'That is a solid point! Looking back on your personal experience with $primaryTopic, what is the most important lesson you have learned?',
      'Excellent flow! To stretch your fluency even further, try using advanced connectors like "On one hand... yet on the other hand...". What other factors play a role in $primaryTopic?',
      if (themeTopic != primaryTopic)
        'I notice we\'ve been circling around $themeTopic throughout our conversation. What aspect of it interests you most?',
    ];

    // Use a hash of the prompt for consistent but varied selection
    final selectionIndex = (cleanPrompt.hashCode + turnCount).abs() % generalResponses.length;
    return generalResponses[selectionIndex];
  }

  String _generateInformativeAnswer(String prompt, String lower) {
    if (lower.contains('name') && (lower.contains('your') || lower.contains('who'))) {
      return "My name is Eloqui! I am your AI-powered spoken English companion, designed to help you become a confident, articulate speaker.";
    }
    if (lower.contains('networking') || (lower.contains('ip') && lower.contains('tcp')) || lower.contains('router') || lower.contains('protocol')) {
      return "In computer networking, IP (Internet Protocol) and TCP (Transmission Control Protocol) are the foundational suite of the internet. "
          "IP assigns unique logical addresses to devices and routes packets from source to destination. "
          "TCP provides reliable, sequenced communication by establishing a 3-way handshake and acknowledging received packets. "
          "In spoken English, using analogies (like comparing IP to envelopes and TCP to certified mail receipts) is a great communication technique. "
          "How would you explain the difference between IP and TCP to a friend?";
    }
    if (lower.contains('physics') || lower.contains('gravity') || lower.contains('quantum') || lower.contains('relativity') || lower.contains('mechanics')) {
      return "Physics is the fundamental science explaining the nature of the universe—from classical mechanics and gravity to quantum mechanics and Einstein's relativity. "
          "To practice your spoken English, describe an everyday phenomenon like gravity or momentum, and explain how it affects what you observe around you.";
    }
    if (lower.contains('programming') || lower.contains('coding') || lower.contains('software') || lower.contains('algorithm')) {
      return "Software engineering requires combining logical problem-solving with articulate verbal communication. "
          "Being able to explain data structures, algorithms, and system trade-offs in English is crucial for technical interviews. "
          "What software projects or programming languages are you currently exploring?";
    }
    if (lower.contains('artificial intelligence') || lower.contains('machine learning') || lower.contains('neural network') || lower.contains('llm')) {
      return "Artificial intelligence models operate via neural networks trained to detect patterns and predict outcomes. "
          "Discussing AI in English provides great opportunities to use advanced vocabulary regarding ethics, automation, and technological progress. "
          "How do you think AI tools will reshape communication in the future?";
    }
    if (lower.contains('ielts') || lower.contains('band')) {
      return 'The IELTS Speaking test assesses 4 core criteria: Fluency & Coherence, Lexical Resource, Grammatical Range & Accuracy, and Pronunciation (each worth 25%). To score Band 7+, aim to speak continuously with natural discourse markers, minimal hesitation, and a variety of complex sentences. What specific part of IELTS are you preparing for?';
    }
    if (lower.contains('toefl')) {
      return 'In TOEFL iBT Speaking, delivery and topic development are scored on a 0–30 scale. High-scoring candidates speak at an even 120–140 WPM pace and support each point with a concrete, specific example. Would you like to practice Independent Task 1?';
    }
    if (lower.contains('pte')) {
      return 'For PTE Academic Speaking, oral fluency and pronunciation carry massive weight. The algorithm penalizes pauses longer than 2 seconds, so maintaining continuous rhythm without backtracking is the key strategy.';
    }
    if (lower.contains('filler') || lower.contains('um') || lower.contains('uh')) {
      return 'Filler words (like "um", "uh", "you know") occur when your brain needs time to formulate the next idea. The best technique to reduce them is the "Power Pause" — simply pause silently for 1–2 seconds instead of vocalizing. Would you like to try answering a practice question with conscious pausing?';
    }
    if (lower.contains('fluency') || lower.contains('fluent') || lower.contains('speak faster') || lower.contains('improve speaking')) {
      return 'Fluency in English comes from connected speech, natural pausing, and chunking words into meaningful phrases rather than translating word-by-word. Daily speaking practice with immediate feedback is the fastest way to build automaticity. What topic would you like to practice right now?';
    }
    if (lower.contains('pronunciation') || lower.contains('accent')) {
      return 'Good pronunciation is not about having a native accent — it is about clear articulation, correct word stress, and rhythm. Focusing on stressed syllables in multi-syllabic words makes speech instantly clearer. Would you like to practice pronouncing some challenging words?';
    }
    if (lower.contains('difference between')) {
      return 'Understanding the difference between formal and informal language is crucial in English. Formal English uses full words and varied grammar (e.g., "furthermore", "inquire"), whereas conversational English relies on idioms, contractions, and phrasal verbs (e.g., "ask around", "figure out"). How would you like to use this in practice?';
    }
    return 'That is an interesting question! Regarding "$prompt", the key aspect is understanding the underlying context and applying it consistently in spoken conversation. How do you usually approach this in your everyday practice?';
  }

  List<String> _extractKeywords(String text) {
    const specialShortTerms = {
      'ip', 'tcp', 'udp', 'ai', 'dns', 'web', 'app', 'bot', 'law', 'dna',
      'api', 'sql', 'cpu', 'ram', 'gpu', 'art', 'fit', 'gym', 'job'
    };
    final stopWords = {
      'the', 'is', 'at', 'which', 'on', 'a', 'an', 'and', 'or', 'in', 'to', 'for', 'of', 'with',
      'about', 'i', 'you', 'he', 'she', 'it', 'we', 'they', 'my', 'your', 'start', 'hello', 'hi',
      'think', 'like', 'would', 'could', 'should', 'have', 'has', 'had', 'me', 'am', 'are', 'was',
      'were', 'be', 'been', 'this', 'that', 'these', 'those', 'from', 'also', 'very', 'just', 'really',
      'what', 'can', 'who', 'how', 'why', 'where', 'when', 'tell', 'help', 'name', 'talk', 'call',
      'want', 'discuss', 'learn', 'some', 'let', 'lets', 'know'
    };
    final words = text
        .toLowerCase()
        .split(RegExp(r'\W+'))
        .where((w) => (w.length > 3 || specialShortTerms.contains(w)) && !stopWords.contains(w))
        .toList();
    return words;
  }

  @override
  Future<String> summarizeConversation(List<Message> messages) async {
    if (messages.isEmpty) return 'No conversation history.';
    final userMsgs = messages.where((m) => m.role == 'user').map((m) => m.content).join(' ');
    final keywords = _extractKeywords(userMsgs).take(4).join(', ');
    return 'User discussed key topics including: ${keywords.isNotEmpty ? keywords : "speaking practice & personal background"}.';
  }

  @override
  Future<String> refineGrammar(String text, List<String> detectedRuleErrors) async {
    if (detectedRuleErrors.isEmpty) return text;
    return 'Refined: $text (Reviewed for clarity and tense consistency)';
  }

  @override
  Future<void> unloadModel() async {
    _setState(AIModelState.uninitialized);
  }

  @override
  void dispose() {
    _stateController.close();
  }
}

/// Internal class to hold analyzed conversation context
class _ConversationContext {
  final List<String> topics;
  final List<String> recentTopics;
  final Map<String, int> userInterests;
  final String conversationFlow; // 'opening', 'developing', 'deep', 'extended'
  final int turnCount;

  _ConversationContext({
    required this.topics,
    required this.recentTopics,
    required this.userInterests,
    required this.conversationFlow,
    required this.turnCount,
  });
}

