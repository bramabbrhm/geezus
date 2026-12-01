import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import '../../../core/services/gym_store.dart';
import '../models/chat_message_model.dart';

/// Controller untuk fitur AI Coach Geezus
/// Menggunakan Gemini REST API langsung (support API key format AQ. maupun AIzaSy.)
/// Dilengkapi fallback multi-model dan penanganan quota/rate-limit otomatis
class AiCoachController extends ChangeNotifier {
  /// Membaca API key dari .env lokal, fallback ke --dart-define
  static String get apiKey {
    try {
      if (dotenv.isInitialized) {
        final envKey = dotenv.env['GEMINI_API_KEY'];
        if (envKey != null && envKey.trim().isNotEmpty) {
          return envKey.trim();
        }
      }
    } catch (_) {}
    return const String.fromEnvironment('GEMINI_API_KEY', defaultValue: '');
  }

  static bool get isApiKeyConfigured {
    final key = apiKey;
    return key.isNotEmpty && key != 'YOUR_GEMINI_API_KEY_HERE' && !key.startsWith('YOUR_');
  }

  static const String _systemPrompt =
      'Kamu adalah Geezus AI Coach, asisten kebugaran, gym, lari, dan nutrisi olahraga yang profesional dan ramah. '
      'ATURAN UTAMA: Kamu HANYA boleh menjawab pertanyaan seputar kebugaran, latihan gym, teknik lari, nutrisi olahraga, hidrasi, dan pemulihan otot (recovery). '
      'Jika pengguna bertanya tentang topik di luar bidang ini (seperti politik, pemrograman, matematika, hiburan, atau sejarah), tolak secara ramah dengan: '
      '"Maaf bro! Sebagai Geezus AI Coach, aku cuma bisa bantu jawab seputar latihan gym, lari, nutrisi, dan recovery otot. Yuk fokus ke target fitnessmu hari ini! 🏋️‍♂️🏃‍♂️"';

  /// Model fallback — dicoba berurutan jika model sebelumnya gagal/quota habis
  static const List<String> _candidateModels = [
    'gemini-flash-latest',       // alias selalu terbaru
    'gemini-flash-lite-latest',  // alias lite selalu terbaru
    'gemini-3.8-flash',
    'gemini-3.7-flash',
    'gemini-3.6-flash',
    'gemini-3.5-flash',
    'gemini-3.5-flash-lite',
    'gemini-2.5-flash',
    'gemini-2.5-flash-lite',
  ];

  static String _preferredModelName = _candidateModels.first;
  String _activeModelName = _preferredModelName;

  /// Riwayat percakapan untuk konteks multi-turn
  final List<Map<String, dynamic>> _chatHistory = [];

  final List<ChatMessage> _messages = [];
  bool _isLoading = false;

  List<ChatMessage> get messages => List.unmodifiable(_messages);
  bool get isLoading => _isLoading;
  String get activeModelName => _activeModelName;

  AiCoachController() {
    _activeModelName = _preferredModelName;
    _initDefaultMessage();
  }

  void _initDefaultMessage() {
    _messages.add(
      ChatMessage(
        text: 'Halo Bro! Selamat datang di Geezus AI Coach. 🏋️‍♂️\n\n'
            'Habis latihan apa hari ini? Kamu bisa:\n'
            '1. 📝 Catat latihan gym untuk menambah Damage Dungeon:\n'
            '   👉 *"Bench Press 40kg 3 set 10 rep"*\n'
            '2. 💬 Tanya seputar tips lari, nutrisi, atau pemulihan otot!\n'
            '   👉 *"Gimana cara recovery otot kaki setelah lari?"*',
        isUser: false,
        time: _getCurrentTime(),
      ),
    );
  }

  Future<void> sendMessage(String text) async {
    final trimmedText = text.trim();
    if (trimmedText.isEmpty || _isLoading) return;

    _messages.add(ChatMessage(text: trimmedText, isUser: true, time: _getCurrentTime()));
    notifyListeners();

    if (_isGymLogPattern(trimmedText)) {
      _handleLocalGymLog(trimmedText);
      return;
    }

    await _sendToGemini(trimmedText);
  }

  bool _isGymLogPattern(String input) {
    final lower = input.toLowerCase();
    if (input.contains('?')) {
      if (RegExp(r'\b(gimana|bagaimana|kenapa|mengapa|berapa|apakah|apa)\b').hasMatch(lower)) {
        return false;
      }
    }
    final hasWeight = RegExp(r'\d+(?:\.\d+)?\s*kg', caseSensitive: false).hasMatch(lower);
    final hasSet = RegExp(r'\d+\s*sets?', caseSensitive: false).hasMatch(lower);
    final hasRep = RegExp(r'\d+\s*reps?', caseSensitive: false).hasMatch(lower);
    return hasWeight && hasSet && hasRep;
  }

  Future<void> _handleLocalGymLog(String input) async {
    try {
      final lower = input.toLowerCase();
      final weightMatch = RegExp(r'(\d+(?:\.\d+)?)\s*kg').firstMatch(lower);
      final setMatch = RegExp(r'(\d+)\s*sets?').firstMatch(lower);
      final repMatch = RegExp(r'(\d+)\s*reps?').firstMatch(lower);

      if (weightMatch == null || setMatch == null || repMatch == null) {
        _sendFallbackFormatNotice();
        return;
      }

      final double? weight = double.tryParse(weightMatch.group(1) ?? '');
      final int? sets = int.tryParse(setMatch.group(1) ?? '');
      final int? reps = int.tryParse(repMatch.group(1) ?? '');

      if (weight == null || sets == null || reps == null ||
          weight <= 0 || weight.isNaN || weight.isInfinite ||
          sets <= 0 || sets > 100 || reps <= 0 || reps > 500 || weight > 2000) {
        _messages.add(ChatMessage(
          text: '⚠️ Angka beban, set, atau repetisi di luar batas wajar.\n'
              '• Beban maksimal: 2000 kg\n• Set maksimal: 100\n• Rep maksimal: 500',
          isUser: false,
          time: _getCurrentTime(),
          isError: true,
        ));
        notifyListeners();
        return;
      }

      String exerciseName = input
          .replaceAll(RegExp(r'\d+(?:\.\d+)?\s*kg', caseSensitive: false), '')
          .replaceAll(RegExp(r'\d+\s*sets?', caseSensitive: false), '')
          .replaceAll(RegExp(r'\d+\s*reps?', caseSensitive: false), '')
          .replaceAll(RegExp(r'\b(habis|catat|saya|latihan|hari ini)\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'[^\w\s\-]'), '')
          .trim()
          .replaceAll(RegExp(r'\s+'), ' ');

      if (exerciseName.isEmpty) exerciseName = 'Gym Workout';

      await GymStore.instance.addLog(exerciseName, weight, sets, reps);

      final double addedVolume = weight * sets * reps;
      final int addedDamage = (addedVolume * 0.08).round();

      _messages.add(ChatMessage(
        text: '🔥 *LATIHAN TERCATAT KE DUNGEON!*\n\n'
            '• Latihan: ${exerciseName.toUpperCase()}\n'
            '• Beban & Reps: $weight kg ($sets set x $reps rep)\n'
            '• Volume Tambahan: +${addedVolume.toInt()} kg\n\n'
            '⚡ *+$addedDamage Damage* berhasil ditambahkan ke Boss Dungeon!',
        isUser: false,
        time: _getCurrentTime(),
      ));
      notifyListeners();
    } catch (e) {
      debugPrint('Error pemrosesan log gym: $e');
      _sendFallbackFormatNotice();
    }
  }

  void _sendFallbackFormatNotice() {
    _messages.add(ChatMessage(
      text: 'Sip bro! Agar masuk ke hitungan *Damage Dungeon*, pastikan menyertakan format **kg**, **set**, dan **rep** ya.\n\n'
          'Contoh: *"Squat 60kg 4 set 8 rep"*',
      isUser: false,
      time: _getCurrentTime(),
    ));
    notifyListeners();
  }

  Future<void> _sendToGemini(String input) async {
    if (!isApiKeyConfigured) {
      _messages.add(ChatMessage(
        text: '🤖 *Geezus AI Coach*\n\n'
            'API Key Gemini belum disetel. Masukkan key di file `.env` pada variabel `GEMINI_API_KEY`.\n\n'
            '💡 *Tips:* Kamu tetap bisa mencatat latihan gym, contoh: *"Bench Press 40kg 3 set 10 rep"*.',
        isUser: false,
        time: _getCurrentTime(),
        isError: true,
      ));
      notifyListeners();
      return;
    }

    _isLoading = true;
    notifyListeners();

    try {
      final String? responseText = await _sendWithFallback(input)
          .timeout(const Duration(seconds: 20));

      _messages.add(responseText != null && responseText.isNotEmpty
          ? ChatMessage(text: responseText, isUser: false, time: _getCurrentTime())
          : ChatMessage(
              text: 'AI Coach tidak memberikan respons. Silakan coba lagi.',
              isUser: false,
              time: _getCurrentTime(),
              isError: true,
            ));
    } on TimeoutException {
      _messages.add(ChatMessage(
        text: '⏱️ *Koneksi lambat/terputus. Pastikan internet aktif dan coba lagi.*',
        isUser: false,
        time: _getCurrentTime(),
        isError: true,
      ));
    } catch (e) {
      debugPrint('Gemini REST error: $e');
      final errLower = e.toString().toLowerCase();
      final isQuota = errLower.contains('429') ||
          errLower.contains('quota') ||
          errLower.contains('resource_exhausted') ||
          errLower.contains('rate limit') ||
          errLower.contains('too many requests');

      _messages.add(ChatMessage(
        text: isQuota
            ? '⚠️ *Semua model Gemini sedang mencapai batas kuota.*\n\nCoba lagi beberapa menit kemudian.'
            : '⚠️ Terjadi kesalahan: ${e.toString()}',
        isUser: false,
        time: _getCurrentTime(),
        isError: true,
      ));
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Kirim ke Gemini REST API langsung — support semua format API key (AQ. maupun AIzaSy.)
  Future<String?> _sendWithFallback(String input) async {
    // Tambah pesan user ke history untuk konteks multi-turn
    _chatHistory.add({'role': 'user', 'parts': [{'text': input}]});

    Object? lastError;

    final modelsToTry = [
      _activeModelName,
      ..._candidateModels.where((m) => m != _activeModelName),
    ];

    for (final modelName in modelsToTry) {
      try {
        final result = await _callGeminiRest(modelName, _chatHistory)
            .timeout(const Duration(seconds: 10));

        if (result != null && result.isNotEmpty) {
          _activeModelName = modelName;
          _preferredModelName = modelName;
          // Tambah respons AI ke history
          _chatHistory.add({'role': 'model', 'parts': [{'text': result}]});
          return result;
        }
      } catch (e) {
        lastError = e;
        debugPrint('Model $modelName gagal: $e');
        final errLower = e.toString().toLowerCase();

        final shouldSkip = errLower.contains('not found') ||
            errLower.contains('no longer available') ||
            errLower.contains('not supported') ||
            errLower.contains('503') ||
            errLower.contains('unavailable') ||
            errLower.contains('429') ||
            errLower.contains('quota') ||
            errLower.contains('resource_exhausted') ||
            errLower.contains('resourceexhausted') ||
            errLower.contains('rate limit') ||
            errLower.contains('too many requests') ||
            e is TimeoutException;

        if (shouldSkip) {
          debugPrint('Model $modelName di-skip, beralih ke berikutnya...');
          continue;
        } else {
          rethrow;
        }
      }
    }

    // Hapus pesan user dari history jika semua model gagal
    if (_chatHistory.isNotEmpty) _chatHistory.removeLast();

    if (lastError != null) throw lastError;
    return null;
  }

  /// HTTP POST ke Gemini generateContent REST endpoint
  Future<String?> _callGeminiRest(
    String modelName,
    List<Map<String, dynamic>> history,
  ) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$modelName:generateContent?key=$apiKey',
    );

    final body = jsonEncode({
      'system_instruction': {
        'parts': [{'text': _systemPrompt}]
      },
      'contents': history,
      'generationConfig': {
        'temperature': 0.7,
        'maxOutputTokens': 1024,
      },
    });

    final response = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: body,
    );

    debugPrint('Gemini [$modelName] status: ${response.statusCode}');

    if (response.statusCode == 200) {
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final candidates = json['candidates'] as List?;
      if (candidates != null && candidates.isNotEmpty) {
        final parts = candidates[0]['content']?['parts'] as List?;
        if (parts != null && parts.isNotEmpty) {
          return parts[0]['text'] as String?;
        }
      }
      return null;
    } else {
      final errorBody = response.body;
      debugPrint('Gemini error body: $errorBody');
      throw Exception('HTTP ${response.statusCode}: $errorBody');
    }
  }

  void clearMessages() {
    _messages.clear();
    _chatHistory.clear();
    _initDefaultMessage();
    notifyListeners();
  }

  String _getCurrentTime() {
    final now = DateTime.now();
    return '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  }
}
