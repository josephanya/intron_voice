import 'dart:typed_data';

import 'intron_file_upload_source.dart';

/// HTTP methods supported by the SDK transport abstraction.
enum IntronHttpMethod {
  /// HTTP GET.
  get,

  /// HTTP POST.
  post,

  /// HTTP PUT.
  put,

  /// HTTP PATCH.
  patch,

  /// HTTP DELETE.
  delete,
}

/// Multipart form field with a text value.
class IntronMultipartField {
  /// Creates a multipart text field.
  const IntronMultipartField({required this.name, required this.value});

  /// Field name.
  final String name;

  /// Field value.
  final String value;
}

/// Multipart form field with streamed file content.
class IntronMultipartFile {
  /// Creates a multipart file field.
  const IntronMultipartFile({required this.name, required this.source});

  /// Field name.
  final String name;

  /// Upload source for this file part.
  final IntronFileUploadSource source;
}

/// Transport-independent HTTP request.
class IntronHttpRequest {
  /// Creates an HTTP request description.
  const IntronHttpRequest({
    required this.method,
    required this.url,
    this.headers = const <String, String>{},
    this.body,
    this.multipartFields = const <IntronMultipartField>[],
    this.multipartFiles = const <IntronMultipartFile>[],
  });

  /// HTTP method.
  final IntronHttpMethod method;

  /// Fully resolved request URL.
  final Uri url;

  /// Request headers.
  final Map<String, String> headers;

  /// Raw request body bytes for non-multipart requests.
  final Uint8List? body;

  /// Multipart text fields.
  final List<IntronMultipartField> multipartFields;

  /// Multipart file fields.
  final List<IntronMultipartFile> multipartFiles;

  /// Creates a copy of this request with selected fields replaced.
  IntronHttpRequest copyWith({
    IntronHttpMethod? method,
    Uri? url,
    Map<String, String>? headers,
    Uint8List? body,
    List<IntronMultipartField>? multipartFields,
    List<IntronMultipartFile>? multipartFiles,
  }) {
    return IntronHttpRequest(
      method: method ?? this.method,
      url: url ?? this.url,
      headers: headers ?? this.headers,
      body: body ?? this.body,
      multipartFields: multipartFields ?? this.multipartFields,
      multipartFiles: multipartFiles ?? this.multipartFiles,
    );
  }
}

/// Transport-independent HTTP response.
class IntronHttpResponse {
  /// Creates an HTTP response description.
  const IntronHttpResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  /// HTTP status code.
  final int statusCode;

  /// Response headers.
  final Map<String, String> headers;

  /// Response body bytes.
  final Uint8List body;
}

/// Injectable HTTP transport used by REST API implementations.
abstract interface class IntronHttpTransport {
  /// Sends [request] and returns the transport response.
  Future<IntronHttpResponse> send(IntronHttpRequest request);

  /// Releases resources owned by the transport.
  Future<void> close();
}
