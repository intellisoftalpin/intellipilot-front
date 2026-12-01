import 'package:flutter/foundation.dart';

/// The meetings whose call screen is open in this window — no ring for
/// those.
class ActiveCalls extends ChangeNotifier {
  ActiveCalls._();

  static final instance = ActiveCalls._();

  final Map<String, int> _open = {};

  bool isOpen(String meetingId) => (_open[meetingId] ?? 0) > 0;

  void opened(String meetingId) {
    _open[meetingId] = (_open[meetingId] ?? 0) + 1;
    notifyListeners();
  }

  void closed(String meetingId) {
    final n = (_open[meetingId] ?? 0) - 1;
    if (n <= 0) {
      _open.remove(meetingId);
    } else {
      _open[meetingId] = n;
    }
    notifyListeners();
  }
}
