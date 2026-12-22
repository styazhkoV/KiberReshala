import 'dart:async';
import 'dart:convert';
import 'dart:io';

enum LlmBackendMode { ollama, openAiCompatible }

const kCoderModel = 'qwen2.5-coder:3b';
const kBusinessModel = 'qwen3:4b';
const kSqlModel = 'flash-sqlite-4b';
const kComplexCoderModel = 'qwen2.5-coder:7b';
const kRagModel = 'granite4:1b';

String? extractLastSqlBlock(String text) {
  final matches = RegExp(
    r'```sql\s*\n([\s\S]*?)\n```',
    caseSensitive: false,
  ).allMatches(text);
  if (matches.isEmpty) return null;
  final sql = matches.last.group(1)?.trim();
  return sql == null || sql.isEmpty ? null : sql;
}

class LlmMessage {
  const LlmMessage({required this.role, required this.content});

  final String role; // 'system' | 'user' | 'assistant'
  final String content;

  Map<String, dynamic> toJson() => {'role': role, 'content': content};
}

class LlmClientConfig {
  const LlmClientConfig({
    this.baseUrl = 'http://127.0.0.1:11434',
    this.model = 'qwen2.5-coder:7b',
    this.mode = LlmBackendMode.ollama,
    this.connectTimeout = const Duration(seconds: 5),
    this.requestTimeout = const Duration(seconds: 120),
    this.temperature = 0.2,
    this.numCtx = 4096,
    this.enableThinking,
  });

  final String baseUrl;
  final String model;
  final LlmBackendMode mode;
  final Duration connectTimeout;
  final Duration requestTimeout;
  final double temperature;
  final int numCtx;
  final bool? enableThinking;

  LlmClientConfig copyWith({
    String? baseUrl,
    String? model,
    LlmBackendMode? mode,
    Duration? connectTimeout,
    Duration? requestTimeout,
    double? temperature,
    int? numCtx,
    bool? enableThinking,
  }) {
    return LlmClientConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      model: model ?? this.model,
      mode: mode ?? this.mode,
      connectTimeout: connectTimeout ?? this.connectTimeout,
      requestTimeout: requestTimeout ?? this.requestTimeout,
      temperature: temperature ?? this.temperature,
      numCtx: numCtx ?? this.numCtx,
      enableThinking: enableThinking ?? this.enableThinking,
    );
  }
}

class LlmCancelToken {
  bool _cancelled = false;
  final List<HttpClient> _clients = <HttpClient>[];

  bool get isCancelled => _cancelled;

  void attach(HttpClient client) {
    _clients.add(client);
    if (_cancelled) {
      client.close(force: true);
    }
  }

  void detach(HttpClient client) {
    _clients.remove(client);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final c in List<HttpClient>.from(_clients)) {
      c.close(force: true);
    }
    _clients.clear();
  }
}

class LlmException implements Exception {
  const LlmException(this.message, {this.statusCode, this.isCancelled = false});

  final String message;
  final int? statusCode;
  final bool isCancelled;

  @override
  String toString() => statusCode != null
      ? 'LlmException($statusCode): $message'
      : 'LlmException: $message';
}

class LlmClient {
  LlmClient({LlmClientConfig? config})
    : config = config ?? const LlmClientConfig();

  final LlmClientConfig config;

  Uri _buildUri(String path) {
    final normalizedBase = config.baseUrl.endsWith('/')
        ? config.baseUrl.substring(0, config.baseUrl.length - 1)
        : config.baseUrl;
    if (normalizedBase.endsWith('/v1') && path == '/v1/chat/completions') {
      return Uri.parse('$normalizedBase/chat/completions');
    }
    if (normalizedBase.endsWith('/v1') &&
        (path == '/v1/models' || path == '/health')) {
      return Uri.parse(
        '$normalizedBase${path == '/v1/models' ? '/models' : '/health'}',
      );
    }
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$normalizedBase$normalizedPath');
  }

  Future<bool> checkHealth() async {
    final paths = config.mode == LlmBackendMode.ollama
        ? const ['/api/tags', '/api/version', '/v1/models']
        : const ['/v1/models', '/health'];

    for (final path in paths) {
      final client = HttpClient()..connectionTimeout = config.connectTimeout;
      try {
        final req = await client
            .getUrl(_buildUri(path))
            .timeout(config.connectTimeout);
        final resp = await req.close().timeout(config.connectTimeout);
        await resp.drain<void>();
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          return true;
        }
      } catch (_) {
        // Try the next supported local endpoint.
      } finally {
        client.close(force: true);
      }
    }
    return false;
  }

  Stream<String> streamChat({
    required List<LlmMessage> messages,
    LlmCancelToken? cancelToken,
    String? modelOverride,
  }) async* {
    if (cancelToken?.isCancelled == true) {
      throw const LlmException(
        'Генерация отменена пользователем',
        isCancelled: true,
      );
    }

    final client = HttpClient()..connectionTimeout = config.connectTimeout;
    cancelToken?.attach(client);

    final modelName = (modelOverride == null || modelOverride.trim().isEmpty)
        ? config.model
        : modelOverride.trim();

    final isOllama = config.mode == LlmBackendMode.ollama;
    final uri = isOllama
        ? _buildUri('/api/chat')
        : _buildUri('/v1/chat/completions');

    final payload = isOllama
        ? <String, dynamic>{
            'model': modelName,
            'stream': true,
            'messages': messages.map((m) => m.toJson()).toList(),
            'options': {
              'temperature': config.temperature,
              'num_ctx': config.numCtx,
              if (config.enableThinking != null)
                'enable_thinking': config.enableThinking,
            },
            if (config.enableThinking != null) 'think': config.enableThinking,
          }
        : <String, dynamic>{
            'model': modelName,
            'stream': true,
            'messages': messages.map((m) => m.toJson()).toList(),
            'temperature': config.temperature,
          };

    try {
      final request = await client.postUrl(uri).timeout(config.connectTimeout);
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.add(utf8.encode(jsonEncode(payload)));

      final response = await request.close().timeout(config.requestTimeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final errBody = await response.transform(utf8.decoder).join();
        final trimmed = errBody.trim();
        if (response.statusCode == 500) {
          throw const LlmException(
            'Локальная модель вернула HTTP 500. Проверьте загрузку Ollama-модели '
            'qwen3.5:4b или qwen2.5-coder:7b.',
            statusCode: 500,
          );
        }
        throw LlmException(
          trimmed.isEmpty
              ? 'Ошибка локального LLM (HTTP ${response.statusCode})'
              : 'HTTP ${response.statusCode}: ${trimmed.length > 300 ? '${trimmed.substring(0, 300)}…' : trimmed}',
          statusCode: response.statusCode,
        );
      }

      final lines = response
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(config.requestTimeout);

      await for (final rawLine in lines) {
        if (cancelToken?.isCancelled == true) {
          throw const LlmException(
            'Генерация отменена пользователем',
            isCancelled: true,
          );
        }

        final line = rawLine.trim();
        if (line.isEmpty) continue;

        final jsonStr = line.startsWith('data:')
            ? line.substring(5).trim()
            : line;
        if (jsonStr == '[DONE]') break;

        Map<String, dynamic>? decoded;
        try {
          final parsed = jsonDecode(jsonStr);
          if (parsed is Map<String, dynamic>) decoded = parsed;
        } catch (_) {
          continue;
        }
        if (decoded == null) continue;

        if (decoded['error'] != null) {
          throw LlmException('Ошибка модели: ${decoded['error']}');
        }

        final delta = isOllama
            ? _extractOllamaChunk(decoded)
            : _extractOpenAiChunk(decoded);
        if (delta.isNotEmpty) {
          yield delta;
        }

        if (isOllama && decoded['done'] == true) {
          break;
        }
      }
    } on LlmException {
      rethrow;
    } on TimeoutException {
      throw const LlmException(
        'Превышено время ожидания ответа от локального LLM',
      );
    } on SocketException {
      if (cancelToken?.isCancelled == true) {
        throw const LlmException(
          'Генерация отменена пользователем',
          isCancelled: true,
        );
      }
      throw LlmException(
        'Нет соединения с локальным LLM (${config.baseUrl}): connection refused. '
        'Запустите Ollama и загрузите модель qwen3.5:4b или qwen2.5-coder:7b.',
      );
    } on HttpException catch (e) {
      if (cancelToken?.isCancelled == true) {
        throw const LlmException(
          'Генерация отменена пользователем',
          isCancelled: true,
        );
      }
      throw LlmException(
        'HTTP-соединение с локальным LLM недоступно: ${e.message}. '
        'Проверьте Ollama на 127.0.0.1:11434.',
      );
    } catch (e) {
      if (cancelToken?.isCancelled == true) {
        throw const LlmException(
          'Генерация отменена пользователем',
          isCancelled: true,
        );
      }
      throw LlmException('Сбой стриминга LLM: $e');
    } finally {
      cancelToken?.detach(client);
      client.close(force: true);
    }
  }

  String _extractOllamaChunk(Map<String, dynamic> json) {
    final msg = json['message'];
    if (msg is Map<String, dynamic>) {
      final content = msg['content'];
      if (content is String && content.isNotEmpty) return content;
    }
    final response = json['response'];
    if (response is String) return response;
    return '';
  }

  String _extractOpenAiChunk(Map<String, dynamic> json) {
    final choices = json['choices'];
    if (choices is List && choices.isNotEmpty) {
      final first = choices.first;
      if (first is Map<String, dynamic>) {
        final delta = first['delta'];
        if (delta is Map<String, dynamic>) {
          final content = delta['content'];
          if (content is String) return content;
        }
      }
    }
    return '';
  }
}
