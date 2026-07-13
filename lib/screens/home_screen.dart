import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/firebase_service.dart';
import '../services/gemini_service.dart';
import '../services/location_service.dart';
import '../services/reminder_service.dart';
import '../widgets/sos_overlay.dart';
import '../widgets/status_indicator.dart';

enum AssistantStatus { idle, listening, thinking, speaking }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final SpeechToText _speech = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  final GeminiService _geminiService = GeminiService();

  AssistantStatus _status = AssistantStatus.idle;
  String _patientId = '';
  String _patientName = 'Friend';
  String _lastAiResponse = 'Hello. I am here with you.';
  String _lastPatientText = '';
  String _partialSpeech = '';
  DateTime _now = DateTime.now();
  bool _showSosOverlay = false;
  bool _speechReady = false;
  bool _finishingListening = false;
  bool _speechHeardAnyWords = false;
  int _speakSequence = 0;

  Timer? _clockTimer;
  Timer? _reminderTimer;
  Timer? _listenTimeoutTimer;
  Timer? _silenceTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _setup();
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _reminderTimer?.cancel();
    _listenTimeoutTimer?.cancel();
    _silenceTimer?.cancel();
    _speech.cancel();
    _tts.stop();
    super.dispose();
  }

  Future<void> _setup() async {
    try {
      await _configureTts();

      final patientId = await FirebaseService.getOrCreatePatientId(context);
      if (!mounted) return;
      
      final patientName = await FirebaseService.getPatientName(patientId);
      
      // Start location updates and reminders in a way that won't crash the UI if they fail
      unawaited(LocationService.startActiveLocationUpdates(patientId));
      unawaited(ReminderService.scheduleDailyReminders(patientId));

      setState(() {
        _patientId = patientId;
        _patientName = patientName;
      });

      _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() => _now = DateTime.now());
        }
      });

      _reminderTimer = Timer.periodic(const Duration(minutes: 1), (_) {
        _speakDueReminder();
      });
      unawaited(_speakDueReminder());
    } catch (_) {
      // Keep the assistant usable even if background services have issues
    }
  }

  Future<void> _configureTts() async {
    try {
      await _tts.setLanguage("en-US");
      await _tts.setSpeechRate(0.5);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {
      // Best-effort initialization
    }
  }

  Future<void> _startListening() async {
    if (_status != AssistantStatus.idle) return;

    await _tts.stop();

    setState(() {
      _status = AssistantStatus.listening;
      _lastPatientText = 'Starting microphone...';
      _partialSpeech = '';
      _finishingListening = false;
      _speechHeardAnyWords = false;
    });

    _speechReady = await _initializeSpeech();

    if (!_speechReady) {
      await _showSpeechProblem('Microphone is not available. Please allow microphone access.');
      return;
    }

    _listenTimeoutTimer?.cancel();
    _silenceTimer?.cancel();

    if (mounted) {
      setState(() => _lastPatientText = 'Listening... please speak now');
    }

    _listenTimeoutTimer = Timer(const Duration(seconds: 15), () {
      if (mounted && _status == AssistantStatus.listening) {
        unawaited(_finishListening());
      }
    });

    try {
      await _speech.listen(
        onResult: _onSpeechResult,
        onSoundLevelChange: (level) {
          if (!mounted || _status != AssistantStatus.listening) return;
          if (!_speechHeardAnyWords && level > 0) {
            setState(() => _lastPatientText = 'I can hear you...');
          }
        },
        listenFor: const Duration(seconds: 15),
        pauseFor: const Duration(seconds: 5),
        partialResults: true,
        cancelOnError: false,
        listenMode: ListenMode.confirmation,
      );

      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (mounted &&
          _status == AssistantStatus.listening &&
          !_speech.isListening &&
          _partialSpeech.trim().isEmpty) {
        await _showSpeechProblem('The microphone did not start. Please check browser microphone permission.');
      }
    } catch (_) {
      _listenTimeoutTimer?.cancel();
      if (mounted) {
        await _showSpeechProblem('The microphone could not start. Please allow microphone access.');
      }
    }
  }

  void _onSpeechResult(SpeechRecognitionResult result) {
    final recognizedWords = result.recognizedWords.trim();
    if (recognizedWords.isEmpty) return;

    setState(() {
      _speechHeardAnyWords = true;
      _partialSpeech = recognizedWords;
      _lastPatientText = _partialSpeech;
    });

    _silenceTimer?.cancel();
    _silenceTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _status == AssistantStatus.listening) {
        unawaited(_finishListening());
      }
    });

    if (result.finalResult) {
      unawaited(_finishListening());
    }
  }

  Future<void> _finishListening() async {
    if (_status != AssistantStatus.listening) return;
    if (_finishingListening) return;
    _finishingListening = true;
    _listenTimeoutTimer?.cancel();
    _silenceTimer?.cancel();

    await _speech.stop().timeout(
      const Duration(seconds: 1),
      onTimeout: () => null,
    );

    final spokenText = _partialSpeech.trim();
    if (spokenText.isEmpty) {
      await _showNoSpeechMessage();
      return;
    }

    setState(() {
      _lastPatientText = spokenText;
      _status = AssistantStatus.thinking;
    });

    try {
      final response = await _geminiService.askPatientAssistant(spokenText);
      await _speakAndShow(response);
    } catch (_) {
      await _speakAndShow('I am having a little trouble, but I am still here with you');
    }
  }

  Future<void> _handleNoSpeech() async {
    if (!mounted || _finishingListening) return;
    _finishingListening = true;
    _listenTimeoutTimer?.cancel();
    _silenceTimer?.cancel();

    await _speech.stop().timeout(
      const Duration(seconds: 1),
      onTimeout: () => null,
    );
    await _showNoSpeechMessage();
  }

  Future<void> _showNoSpeechMessage() async {
    if (!mounted) return;
    setState(() {
      _lastPatientText = '';
      _partialSpeech = '';
    });
    await _speakAndShow('I am here, whenever you are ready');
  }

  Future<void> _showSpeechProblem(String message) async {
    if (!mounted) return;
    _listenTimeoutTimer?.cancel();
    _silenceTimer?.cancel();
    _finishingListening = true;
    await _speech.cancel();
    setState(() {
      _lastPatientText = message;
      _partialSpeech = '';
    });
    await _speakAndShow(message);
  }

  Future<bool> _initializeSpeech() {
    return _speech.initialize(
      onError: (error) {
        if (_status != AssistantStatus.listening) return;

        final rawMessage = error.errorMsg;
        final message = rawMessage.toLowerCase();

        if (message.contains('not-allowed') ||
            message.contains('permission') ||
            message.contains('denied')) {
          unawaited(_showSpeechProblem('Microphone permission is blocked. Please allow it and try again.'));
          return;
        }

        if (!_speechHeardAnyWords) {
          unawaited(_showSpeechProblem('Microphone error: $rawMessage'));
        }
      },
      onStatus: (status) {
        if (status != 'done' || _status != AssistantStatus.listening) return;

        if (_partialSpeech.trim().isEmpty) {
          return;
        }

        unawaited(_finishListening());
      },
    );
  }

  Future<void> _speakAndShow(String text) async {
    if (!mounted) return;
    final speakId = ++_speakSequence;
    await _speech.cancel();
    await _tts.stop();

    if (!mounted) return;
    setState(() {
      _lastAiResponse = text;
      _status = AssistantStatus.speaking;
    });

    await _tts.speak(text);

    if (!mounted || speakId != _speakSequence) return;
    setState(() => _status = AssistantStatus.idle);
  }

  Future<void> _repeatLastResponse() async {
    await _speakAndShow(_lastAiResponse);
  }

  Future<void> _callForHelp() async {
    setState(() => _status = AssistantStatus.thinking);

    final phone = await _getEmergencyPhone();
    if (phone == null || phone.isEmpty) {
      await _speakAndShow('Please add a caregiver phone number first.');
      return;
    }

    final position = await LocationService.getBestEffortPosition();
    final incidentPatientId = _patientId.isEmpty ? 'unknown_patient' : _patientId;
    final logged = await FirebaseService.logSosIncident(
      patientId: incidentPatientId,
      latitude: position?.latitude,
      longitude: position?.longitude,
      emergencyPhone: phone,
      status: 'calling',
    );

    final launchedHelp = await _launchEmergencyHelp(phone, position);

    if (!logged && !launchedHelp) {
      await _speakAndShow('I could not call right now. Please stay where you are.');
      return;
    }

    if (!mounted) return;
    setState(() {
      _showSosOverlay = true;
      _status = AssistantStatus.speaking;
    });
    await _speakAndShow('Help is on the way');

    Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() {
        _showSosOverlay = false;
        _status = AssistantStatus.idle;
      });
    });
  }

  Future<String?> _getEmergencyPhone() async {
    final prefs = await SharedPreferences.getInstance();
    final savedPhone = prefs.getString('emergencyPhone')?.trim();
    if (savedPhone != null && savedPhone.isNotEmpty) return savedPhone;
    if (!mounted) return null;

    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Emergency Phone'),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Caregiver phone number',
              hintText: '+1 555 123 4567',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(null),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final value = controller.text.trim();
                if (value.isEmpty) return;
                await prefs.setString('emergencyPhone', value);
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop(value);
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  Future<bool> _launchEmergencyHelp(String? phone, dynamic position) async {
    if (phone == null || phone.isEmpty) return false;

    final locationText = position == null
        ? ''
        : ' My location is https://maps.google.com/?q=${position.latitude},${position.longitude}';
    final sms = Uri(
      scheme: 'sms',
      path: phone,
      queryParameters: {'body': 'MemorAid SOS. I need help.$locationText'},
    );
    final call = Uri(scheme: 'tel', path: phone);

    try {
      if (await launchUrl(call, mode: LaunchMode.externalApplication)) {
        return true;
      }
    } catch (_) {
      // Some browsers/devices do not support tel links; SMS can still work.
    }

    try {
      if (await launchUrl(sms, mode: LaunchMode.externalApplication)) {
        return true;
      }
    } catch (_) {
      return false;
    }

    return false;
  }

  Future<void> _speakDueReminder() async {
    if (_patientId.isEmpty || _status != AssistantStatus.idle) return;

    final reminder = await ReminderService.nextDueReminder(_patientId);
    if (reminder == null) return;

    await _speakAndShow(reminder.message);
    await FirebaseService.acknowledgeReminder(_patientId, reminder.id);
  }

  String get _greeting {
    final hour = _now.hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  String get _dateTimeText => DateFormat('EEEE, MMMM d  h:mm a').format(_now);

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _GreetingBar(
                    greeting: '$_greeting, $_patientName',
                    dateTime: _dateTimeText,
                  ),
                  const SizedBox(height: 20),
                  Expanded(
                    child: _MessageCard(
                      aiText: _lastAiResponse,
                      patientText: _lastPatientText,
                    ),
                  ),
                  const SizedBox(height: 18),
                  StatusIndicator(status: _status),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: _status == AssistantStatus.idle ? _startListening : null,
                    icon: const Icon(Icons.mic_rounded, size: 30),
                    label: const Text('Talk to Me'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF2F80ED),
                      foregroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _repeatLastResponse,
                          icon: const Icon(Icons.replay_rounded),
                          label: const Text('Repeat That'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0F9F9A),
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _callForHelp,
                          icon: const Icon(Icons.favorite_rounded),
                          label: const Text('Call for Help'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFD94B4B),
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_showSosOverlay) const SosOverlay(),
      ],
    );
  }
}

class _GreetingBar extends StatelessWidget {
  const _GreetingBar({required this.greeting, required this.dateTime});

  final String greeting;
  final String dateTime;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFD9ECFF),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            greeting,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Color(0xFF113B66),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            dateTime,
            style: const TextStyle(fontSize: 18, color: Color(0xFF315C83)),
          ),
        ],
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.aiText, required this.patientText});

  final String aiText;
  final String patientText;

  @override
  Widget build(BuildContext context) {
    final saidText = patientText.isEmpty ? 'You can press the button and talk to me.' : 'You said: $patientText';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF174A7A).withValues(alpha: 0.10),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              aiText,
              style: const TextStyle(
                fontSize: 28,
                height: 1.25,
                fontWeight: FontWeight.w800,
                color: Color(0xFF102A43),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              saidText,
              style: const TextStyle(
                fontSize: 18,
                height: 1.35,
                color: Color(0xFF526D82),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
