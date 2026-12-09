import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

/// Fork (Paketabbau 09.12.26): schlichtes debugPrint statt colored_logger –
/// Farben brauchte nur die Konsole beim Entwickeln; ein Paket weniger in
/// App und Lizenzen. Ausgabe weiter nur im Debug-Build (kDebugMode).
class Logger {
  final DateFormat _dateFormat = DateFormat('yyyy-MM-dd HH:mm:ss');
  final String? _name;
  final int _maxHistorySize;
  final List<String> _history = [];

  Logger(this._name, {int maxHistorySize = 100})
    : _maxHistorySize = maxHistorySize;

  void _addToHistory(String message) {
    _history.add(message);
    if (_history.length > _maxHistorySize) {
      _history.removeAt(0);
    }
  }

  void i(dynamic message) {
    if (kDebugMode) {
      final msg = message.toString();
      debugPrint(
        '${_dateFormat.format(DateTime.now())}    [INFO] $_name: $msg',
      );
      _addToHistory('[INFO] $msg');
    }
  }

  void e(dynamic message, {StackTrace? stackTrace}) {
    if (kDebugMode) {
      final msg = message.toString();
      debugPrint(
        '${_dateFormat.format(DateTime.now())}   [ERROR] $_name: $msg',
      );
      _addToHistory('[ERROR] $msg');
      if (stackTrace != null) {
        debugPrintStack(stackTrace: stackTrace, label: _name);
        _addToHistory('[STACKTRACE] $stackTrace');
      }
    }
  }

  void w(dynamic message) {
    if (kDebugMode) {
      final msg = message.toString();
      debugPrint(
        '${_dateFormat.format(DateTime.now())} [WARNING] $_name: $msg',
      );
      _addToHistory('[WARNING] $msg');
    }
  }

  void d(dynamic message) {
    if (kDebugMode) {
      final msg = message.toString();
      debugPrint(
        '${_dateFormat.format(DateTime.now())}   [DEBUG] $_name: $msg',
      );
      _addToHistory('[DEBUG] $msg');
    }
  }

  String getHistory() => _history.join("\n");
}

class MemoryLogger {
  StringBuffer logs = StringBuffer();

  void log(String message) {
    logs.write('${DateTime.now().toIso8601String().split(".")[0]}| $message\n');
  }

  void write(String message) {
    logs.write('$message\n');
  }
}

Logger logger = Logger('Lanis', maxHistorySize: 100);
Logger backgroundLogger = Logger('Lanis BG', maxHistorySize: 0);
