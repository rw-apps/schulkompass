import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liblanis/liblanis.dart';

/// Nachbau von http.ClientException (Cronet/Cupertino), ohne Abhängigkeit.
class ClientException implements Exception {
  ClientException(this.message);
  final String message;
  @override
  String toString() => 'ClientException: $message';
}

void main() {
  final ro = RequestOptions(path: 'https://portal.example/nachrichten.php');
  DioException err(DioExceptionType type, [Object? error, int? status]) =>
      DioException(
        requestOptions: ro,
        type: type,
        error: error,
        response: status == null
            ? null
            : Response(requestOptions: ro, statusCode: status),
      );

  test('Nach dem Absenden ohne Antwort: unklar', () {
    expect(sendResultUnclear(err(DioExceptionType.receiveTimeout)), isTrue);
    expect(
      sendResultUnclear(
        err(
          DioExceptionType.unknown,
          const HttpException('Connection closed before full header'),
        ),
      ),
      isTrue,
    );
    // Android (Cronet): Abriss beim Warten auf die Antwort.
    expect(
      sendResultUnclear(
        err(
          DioExceptionType.unknown,
          ClientException('Cronet exception: net::ERR_CONNECTION_RESET'),
        ),
      ),
      isTrue,
    );
    expect(
      sendResultUnclear(err(DioExceptionType.badResponse, null, 504)),
      isTrue,
    );
    expect(
      sendResultUnclear(err(DioExceptionType.badResponse, null, 502)),
      isTrue,
    );
  });

  test('Sicher nicht gesendet: fehlgeschlagen', () {
    for (final code in [
      'NAME_NOT_RESOLVED',
      'INTERNET_DISCONNECTED',
      'CONNECTION_REFUSED',
      'CONNECTION_TIMED_OUT',
      'CERT_AUTHORITY_INVALID',
      'SSL_PROTOCOL_ERROR',
    ]) {
      expect(
        sendResultUnclear(
          err(
            DioExceptionType.unknown,
            ClientException('Cronet exception: net::ERR_$code'),
          ),
        ),
        isFalse,
        reason: code,
      );
    }
    expect(
      sendResultUnclear(
        err(
          DioExceptionType.connectionError,
          const SocketException('Failed host lookup'),
        ),
      ),
      isFalse,
    );
    expect(sendResultUnclear(err(DioExceptionType.sendTimeout)), isFalse);
    expect(sendResultUnclear(err(DioExceptionType.connectionTimeout)), isFalse);
    expect(
      sendResultUnclear(err(DioExceptionType.badResponse, null, 403)),
      isFalse,
    );
    expect(sendResultUnclear(err(DioExceptionType.cancel)), isFalse);
  });
}
