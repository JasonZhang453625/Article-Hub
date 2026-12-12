import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../config/backend_config.dart';
import '../models/article_attachment.dart';
import '../models/image_understanding_document.dart';
import 'auth_service.dart';
import 'local_image_importer.dart';

const String imageUnderstandingPromptVersion = 'image-understanding-v1';
const String senseNovaProvider = 'sensenova';
const String senseNovaModel = 'sensenova-6.8-flash-lite';
const String mimoImageProvider = 'mimo';
const String mimoImageModel = 'mimo-v2.5';
const String openAiCompatibleImageProvider = 'openai-compatible';

String imageProviderForModel(String model) {
  final normalized = model.trim().toLowerCase();
  if (normalized.contains('sensenova')) return senseNovaProvider;
  if (normalized.contains('mimo')) return mimoImageProvider;
  return openAiCompatibleImageProvider;
}

class ImageUnderstandingUpload {
  final ArticleAttachment attachment;
  final Uint8List bytes;

  const ImageUnderstandingUpload({
    required this.attachment,
    required this.bytes,
  });
}

abstract interface class ImageUnderstandingGateway {
  Future<ImageUnderstandingDocument> understand({
    required String articleId,
    required List<ImageUnderstandingUpload> images,
    required String locale,
  });
}

abstract interface class IdentifiedImageUnderstandingGateway
    implements ImageUnderstandingGateway {
  String get provider;
  String get model;
}

typedef ImageUnderstandingSessionGetter = AuthSession? Function();
typedef ImageUnderstandingSessionRefresher = Future<AuthSession?> Function();

class ImageUnderstandingService implements IdentifiedImageUnderstandingGateway {
  final http.Client _client;
  final ImageUnderstandingSessionGetter _getSession;
  final ImageUnderstandingSessionRefresher _refreshSession;
  @override
  final String provider;
  @override
  final String model;
  final Duration timeout;

  ImageUnderstandingService({
    http.Client? client,
    required ImageUnderstandingSessionGetter getSession,
    required ImageUnderstandingSessionRefresher refreshSession,
    this.model = senseNovaModel,
    String? provider,
    this.timeout = const Duration(seconds: 90),
  }) : _client = client ?? http.Client(),
       _getSession = getSession,
       _refreshSession = refreshSession,
       provider = provider ?? imageProviderForModel(model);

  @override
  Future<ImageUnderstandingDocument> understand({
    required String articleId,
    required List<ImageUnderstandingUpload> images,
    required String locale,
  }) async {
    await _validateUploads(images);
    var session = _getSession();
    if (session == null) {
      throw const ImageUnderstandingException(
        code: 'login_required',
        message: 'Sign in before processing images.',
        retryable: false,
      );
    }
    if (!BackendConfig.isConfigured) {
      throw const ImageUnderstandingException(
        code: 'backend_not_configured',
        message: 'Memora backend is not configured.',
        retryable: false,
      );
    }

    final clientRequestId = _clientRequestId(articleId, images);
    var providerResponse = await _uploadToBackend(
      session: session,
      articleId: articleId,
      clientRequestId: clientRequestId,
      images: images,
      locale: locale,
    );
    if (providerResponse.statusCode == 401) {
      session = await _refreshSession();
      if (session == null) {
        throw const ImageUnderstandingException(
          code: 'login_required',
          message: 'Your session has expired. Sign in again.',
          retryable: false,
        );
      }
      providerResponse = await _uploadToBackend(
        session: session,
        articleId: articleId,
        clientRequestId: clientRequestId,
        images: images,
        locale: locale,
      );
    }
    if (providerResponse.statusCode < 200 ||
        providerResponse.statusCode >= 300) {
      throw _decodeBackendError(providerResponse);
    }

    try {
      final document = _decodeBackendDocument(
        providerResponse,
        images: images,
        fallbackRequestId: clientRequestId,
      );
      _validateDocument(document, images);
      return document;
    } on ImageUnderstandingException {
      rethrow;
    } on FormatException catch (error) {
      throw ImageUnderstandingException(
        code: 'invalid_response',
        message: error.message,
        retryable: true,
      );
    }
  }

  /// Uploads the ordered image set to the Memora backend, which proxies to
  /// the image model provider. The backend is responsible for parsing,
  /// validating and normalizing the provider output, so this method only
  /// needs to decode the already-validated result envelope.
  Future<http.Response> _uploadToBackend({
    required AuthSession session,
    required String articleId,
    required String clientRequestId,
    required List<ImageUnderstandingUpload> images,
    required String locale,
  }) {
    final request =
        http.MultipartRequest(
            'POST',
            BackendConfig.uri('/ai/image-understanding'),
          )
          ..headers['Authorization'] = 'Bearer ${session.accessToken}'
          ..headers['Accept'] = 'application/json'
          ..headers['Idempotency-Key'] = clientRequestId
          ..fields['metadata'] = jsonEncode({
            'schemaVersion': 1,
            'clientRequestId': clientRequestId,
            'articleId': articleId,
            'promptVersion': imageUnderstandingPromptVersion,
            'locale': locale,
            'provider': provider,
            'model': model,
            'images': [
              for (final upload in images)
                {
                  'attachmentId': upload.attachment.id,
                  'order': upload.attachment.order,
                  'mimeType': upload.attachment.mimeType.toLowerCase(),
                  'byteLength': upload.attachment.byteLength,
                  'sha256': upload.attachment.sha256,
                },
            ],
          });

    for (final upload in images) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'images',
          upload.bytes,
          filename: upload.attachment.originalFileName,
          contentType: http.MediaType(
            'image',
            upload.attachment.mimeType.toLowerCase().replaceFirst('image/', ''),
          ),
        ),
      );
    }

    return _client
        .send(request)
        .timeout(
          timeout,
          onTimeout: () {
            throw const ImageUnderstandingException(
              code: 'provider_timeout',
              message: 'Image understanding timed out.',
              retryable: true,
            );
          },
        )
        .then(http.Response.fromStream);
  }

  ImageUnderstandingDocument _decodeBackendDocument(
    http.Response response, {
    required List<ImageUnderstandingUpload> images,
    required String fallbackRequestId,
  }) {
    final envelope = _decodeObject(response.bodyBytes);
    if (envelope['schemaVersion'] != 1) {
      throw const FormatException('Memora returned an invalid response schema');
    }
    final result = envelope['result'];
    if (result is! Map<String, dynamic>) {
      throw const FormatException(
        'Memora returned no image understanding result',
      );
    }
    final modelJson = Map<String, dynamic>.from(result);
    modelJson
      ..['requestId'] = envelope['requestId'] is String
          ? envelope['requestId']
          : fallbackRequestId
      ..['provider'] = result['provider'] is String
          ? result['provider']
          : provider
      ..['model'] = result['model'] is String ? result['model'] : model
      ..['promptVersion'] = imageUnderstandingPromptVersion
      ..['generatedAt'] = DateTime.now().toUtc().toIso8601String()
      ..['sourceImages'] = images
          .map(
            (upload) => {
              'attachmentId': upload.attachment.id,
              'order': upload.attachment.order,
              'sha256': upload.attachment.sha256,
            },
          )
          .toList();
    final usage = result['usage'];
    if (usage is Map) {
      modelJson['usage'] = {
        'inputTokens': usage['inputTokens'] is int ? usage['inputTokens'] : 0,
        'outputTokens': usage['outputTokens'] is int
            ? usage['outputTokens']
            : 0,
      };
    }
    return ImageUnderstandingDocument.fromJson(modelJson);
  }

  Future<void> _validateUploads(List<ImageUnderstandingUpload> images) async {
    await _validateImageUploads(images);
  }

  void _validateDocument(
    ImageUnderstandingDocument document,
    List<ImageUnderstandingUpload> images,
  ) {
    _validateImageDocument(
      document,
      images,
      expectedProvider: provider,
      expectedModel: model,
    );
  }

  String _clientRequestId(
    String articleId,
    List<ImageUnderstandingUpload> images,
  ) {
    return _imageClientRequestId(
      articleId,
      images,
      provider: provider,
      model: model,
    );
  }

  ImageUnderstandingException _decodeBackendError(http.Response response) {
    var code = 'image_understanding_failed';
    var message = 'Image understanding failed.';
    var retryable = response.statusCode == 429 || response.statusCode >= 500;
    String? requestId;
    try {
      final decoded = _decodeObject(response.bodyBytes);
      final error = decoded['error'];
      if (error is Map) {
        if (error['code'] is String) code = error['code'] as String;
        if (error['message'] is String) message = error['message'] as String;
        if (error['retryable'] is bool) {
          retryable = error['retryable'] as bool;
        }
        if (error['requestId'] is String) {
          requestId = error['requestId'] as String;
        }
      }
    } catch (_) {}
    return ImageUnderstandingException(
      code: code,
      message: message,
      retryable: retryable,
      statusCode: response.statusCode,
      requestId: requestId,
    );
  }

  Map<String, dynamic> _decodeObject(List<int> bytes) {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is Map<String, dynamic>) return decoded;
    throw const FormatException('Expected a JSON object');
  }

  void dispose() => _client.close();
}

class ImageUnderstandingException implements Exception {
  final String code;
  final String message;
  final bool retryable;
  final int? statusCode;
  final String? requestId;

  const ImageUnderstandingException({
    required this.code,
    required this.message,
    required this.retryable,
    this.statusCode,
    this.requestId,
  });

  @override
  String toString() => message;
}

String _hex(List<int> bytes) {
  return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
}

Future<void> _validateImageUploads(
  List<ImageUnderstandingUpload> images,
) async {
  if (images.isEmpty || images.length > maxImagesPerMemory) {
    throw ImageUnderstandingException(
      code: 'invalid_input',
      message: 'Select between 1 and $maxImagesPerMemory images.',
      retryable: false,
    );
  }
  final ids = <String>{};
  final orders = <int>{};
  for (final upload in images) {
    final attachment = upload.attachment;
    if (!attachment.isImage ||
        !supportedImageUnderstandingMimeTypes.contains(
          attachment.mimeType.toLowerCase(),
        ) ||
        !attachment.hasUploadFingerprint ||
        upload.bytes.length != attachment.byteLength ||
        !ids.add(attachment.id) ||
        !orders.add(attachment.order)) {
      throw const ImageUnderstandingException(
        code: 'invalid_input',
        message: 'One or more image attachments are invalid.',
        retryable: false,
      );
    }
    final digest = await Sha256().hash(upload.bytes);
    if (_hex(digest.bytes) != attachment.sha256.toLowerCase()) {
      throw const ImageUnderstandingException(
        code: 'attachment_changed',
        message: 'An image changed after it was added.',
        retryable: false,
      );
    }
  }
}

void _validateImageDocument(
  ImageUnderstandingDocument document,
  List<ImageUnderstandingUpload> images, {
  required String expectedProvider,
  required String expectedModel,
}) {
  if (document.schemaVersion != 1 ||
      document.provider != expectedProvider ||
      document.model != expectedModel ||
      document.promptVersion != imageUnderstandingPromptVersion ||
      document.combinedMarkdown.trim().isEmpty ||
      document.pages.length != images.length ||
      !document.matchesAttachments(
        images.map((upload) => upload.attachment).toList(),
        expectedPromptVersion: imageUnderstandingPromptVersion,
      )) {
    throw const FormatException(
      'Image understanding result is incomplete or does not match the images.',
    );
  }
  final expectedPages = {
    for (final upload in images)
      '${upload.attachment.id}:${upload.attachment.order}',
  };
  final actualPages = {
    for (final page in document.pages) '${page.attachmentId}:${page.order}',
  };
  if (expectedPages.length != actualPages.length ||
      !expectedPages.containsAll(actualPages)) {
    throw const FormatException(
      'Image understanding result contains missing or duplicate pages.',
    );
  }
}

String _imageClientRequestId(
  String articleId,
  List<ImageUnderstandingUpload> images, {
  required String provider,
  required String model,
}) {
  final fingerprint = images
      .map(
        (upload) =>
            '${upload.attachment.order}:${upload.attachment.id}:${upload.attachment.sha256}',
      )
      .join('|');
  return const Uuid().v5(
    Namespace.url.value,
    '$articleId|$imageUnderstandingPromptVersion|$provider|$model|$fingerprint',
  );
}
