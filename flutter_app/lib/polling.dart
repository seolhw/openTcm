import 'dart:async';

class SyncPolling {
  SyncPolling(this.check);
  final Future<bool> Function() check;
  Timer? _timer;
  bool _running = false, _foreground = false;
  int _delay = 5;
  void pause() {
    _foreground = false;
    _timer?.cancel();
  }

  void resume() {
    _foreground = true;
    run();
  }

  Future<void> run() async {
    if (!_foreground || _running) return;
    _timer?.cancel();
    _running = true;
    try {
      final success = await check();
      _delay = success ? 5 : (_delay * 2).clamp(5, 60);
    } finally {
      _running = false;
      if (_foreground) {
        _timer = Timer(Duration(seconds: _delay), run);
      }
    }
  }
}
